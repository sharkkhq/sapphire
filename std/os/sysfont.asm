// std/os/sysfont.asm — Layer 2: Cross-Platform System Font Discovery, Enumeration & SFNT Metadata
// Targets: Linux (`sysv_x64`, `aapcs64`) and Windows (`win64_x64`, `win64_a64`).
// Dependencies:
//   - Linux:   std/abi/linux.asm, std/str.asm, std/cli_posix.asm, std/unicode.asm,
//              std/os/linux_fs.asm, std/os/linux_proc.asm
//   - Windows: std/abi/win32.asm, std/os/win32_fs.asm, std/os/win32_proc.asm
// Regions: text (0 bytes emitted on import; zero writable globals; strict W^X)
//
// Callers emit:
//   - Linux:   str.text, cli.text, uni.rodata, uni.text, lfs.text, proc.text, sf.text
//   - Windows: wfs.text, wproc.text, sf.text (plus wfs/wproc iat/idt/rdata)

if_arch x86
    bits 64
end

// ---- Shared Constants (0 bytes emitted) ----

SYSFONT_FLAG_MONO       = 1
SYSFONT_FLAG_BOLD       = 2
SYSFONT_FLAG_ITALIC     = 4
SYSFONT_FLAG_MONO_KNOWN = 8
SYSFONT_FLAG_HAS_REG    = 16
SYSFONT_FLAG_HAS_BOLD   = 32

SYSFONT_FILTER_ALL      = 0
SYSFONT_FILTER_MONO     = 1
SYSFONT_FILTER_PROP     = 2

// ---- Shared Caller-Owned Structs (0 bytes emitted) ----

struct SysfontMeta, layout=c
    family:    u8[128]      // +0   NUL-terminated UTF-8 family name
    subfamily: u8[64]       // +128 NUL-terminated UTF-8 subfamily/style name
    flags:     u32          // +192 SYSFONT_FLAG_MONO | BOLD | ITALIC | MONO_KNOWN
    ttc_count: u32          // +196 face count (1 for standalone SFNT, >=1 for TTC)
end
assert SysfontMeta.SIZE      == 200
assert SysfontMeta.ALIGN     == 4
assert SysfontMeta.family    == 0
assert SysfontMeta.subfamily == 128
assert SysfontMeta.flags     == 192
assert SysfontMeta.ttc_count == 196

struct SysfontEntry, layout=c
    family:    u8[128]      // +0   NUL-terminated UTF-8 human-readable family name
    reg_path:  u8[256]      // +128 NUL-terminated path to Regular face (or empty)
    bold_path: u8[256]      // +384 NUL-terminated path to Bold face (or empty)
    flags:     u32          // +640 SYSFONT_FLAG_MONO | MONO_KNOWN | HAS_REG | HAS_BOLD
    ttc_index: u32          // +644 face index (0 for single-face TTF/OTF)
end
assert SysfontEntry.SIZE      == 648
assert SysfontEntry.ALIGN     == 4
assert SysfontEntry.family    == 0
assert SysfontEntry.reg_path  == 128
assert SysfontEntry.bold_path == 384
assert SysfontEntry.flags     == 640
assert SysfontEntry.ttc_index == 644

if_abi win64
    import "../abi/win32.asm" as w32
    import "win32_fs.asm" as wfs
    import "win32_proc.asm" as wproc
elseif_abi none
else
    import "../abi/linux.asm" as sys
    import "../str.asm" as str
    import "../cli_posix.asm" as cli
    import "../unicode.asm" as uni
    import "linux_fs.asm" as lfs
    import "linux_proc.asm" as proc
end

if_abi none
else

if_abi win64

// ---- Windows Public Routine Contracts (<= 4 GP args) ----

// hydro: function sysfont_parse_sfnt(buf: *const u8, buf_len: usize, out_meta: *SysfontMeta): u64
contract sysfont_parse_sfnt
    inputs    abi.arg0, abi.arg1, abi.arg2
    outputs   abi.ret0
    clobbers  abi.volatile, abi.lr, flags
    stack_max 512
    stack_net 0
end

// hydro: function sysfont_resolve_win(query_cstr: *const u8, out_reg_path: *u8, out_bold_path: *u8, cap: usize): u64
contract sysfont_resolve_win
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
    outputs   abi.ret0
    clobbers  abi.volatile, abi.lr, flags
    stack_max 2560
    stack_net 0
end

// hydro: function sysfont_enumerate(filter_flags: u64, envp_or_null: **const u8, out_entries: *SysfontEntry, max_entries: usize): usize
contract sysfont_enumerate
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
    outputs   abi.ret0
    clobbers  abi.volatile, abi.lr, flags
    stack_max 9216
    stack_net 0
end

// ---- Windows Internal Helper Contracts ----

contract _sf_w_utf16be_to_utf8
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
    outputs   abi.ret0
    clobbers  abi.volatile, abi.lr, flags
    stack_max 128
    stack_net 0
end

contract _sf_w_parse_post
    inputs    abi.arg0, abi.arg1, abi.arg2
    outputs   none
    clobbers  abi.volatile, flags
    stack_max 0
    stack_net 0
end

contract _sf_w_parse_os2
    inputs    abi.arg0, abi.arg1, abi.arg2
    outputs   none
    clobbers  abi.volatile, flags
    stack_max 0
    stack_net 0
end

contract _sf_w_parse_name
    inputs    abi.arg0, abi.arg1, abi.arg2
    outputs   none
    clobbers  abi.volatile, abi.lr, flags
    stack_max 320
    stack_net 0
end

contract _sf_w_read_file_meta
    inputs    abi.arg0, abi.arg1
    outputs   abi.ret0
    clobbers  abi.volatile, abi.lr, flags
    stack_max 6656
    stack_net 0
end

contract _sf_w_eq_ci
    inputs    abi.arg0, abi.arg1
    outputs   abi.ret0
    clobbers  abi.volatile, flags
    stack_max 0
    stack_net 0
end

contract _sf_w_contains_ci
    inputs    abi.arg0, abi.arg1
    outputs   abi.ret0
    clobbers  abi.volatile, flags
    stack_max 0
    stack_net 0
end

contract _sf_w_is_font_ext
    inputs    abi.arg0
    outputs   abi.ret0
    clobbers  abi.volatile, flags
    stack_max 0
    stack_net 0
end

contract _sf_w_copy_z
    inputs    abi.arg0, abi.arg1, abi.arg2
    outputs   abi.ret0
    clobbers  abi.volatile, flags
    stack_max 0
    stack_net 0
end

contract _sf_w_scan_dir_enum
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
    outputs   none
    clobbers  abi.volatile, abi.lr, flags
    stack_max 8192
    stack_net 0
end

contract _sf_w_scan_dir_resolve
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
    outputs   abi.ret0
    clobbers  abi.volatile, abi.lr, flags
    stack_max 1536
    stack_net 0
end

else

// ---- Linux Public Routine Contracts ----

// hydro: function sysfont_resolve(query_cstr: *const u8, envp: **const u8, out_reg_path: *u8, out_bold_path: *u8, cap: usize): u64
contract sysfont_resolve
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4
    outputs   abi.ret0
    clobbers  abi.volatile_gp, abi.syscall_clobbers, flags
    stack_max 6656
    stack_net 0
end

// hydro: function sysfont_fc_match_exe(exe_path: *const u8, query_cstr: *const u8, envp: **const u8, out_path: *u8, cap: usize): u64
contract sysfont_fc_match_exe
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4
    outputs   abi.ret0
    clobbers  abi.volatile_gp, abi.syscall_clobbers, flags
    stack_max 1280
    stack_net 0
end

// hydro: function sysfont_parse_kdeglobals(buf: *const u8, len: usize, key_cstr: *const u8, out_family: *u8, cap: usize): u64
contract sysfont_parse_kdeglobals
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4
    outputs   abi.ret0
    clobbers  abi.volatile_gp, flags
    stack_max 192
    stack_net 0
end

// hydro: function sysfont_parse_fontconfig(buf: *const u8, len: usize, alias_cstr: *const u8, out_family: *u8, cap: usize): u64
contract sysfont_parse_fontconfig
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4
    outputs   abi.ret0
    clobbers  abi.volatile_gp, flags
    stack_max 256
    stack_net 0
end

// hydro: function sysfont_scan_confd(conf_d_path: *const u8, alias_cstr: *const u8, out_family: *u8, cap: usize): u64
contract sysfont_scan_confd
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
    outputs   abi.ret0
    clobbers  abi.volatile_gp, abi.syscall_clobbers, flags
    stack_max 3584
    stack_net 0
end

// hydro: function sysfont_scan_dir(dir_path: *const u8, family_cstr: *const u8, out_reg_path: *u8, out_bold_path: *u8, cap: usize): u64
contract sysfont_scan_dir
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4
    outputs   abi.ret0
    clobbers  abi.volatile_gp, abi.syscall_clobbers, flags
    stack_max 4096
    stack_net 0
end

// hydro: function sysfont_parse_sfnt(buf: *const u8, buf_len: usize, out_meta: *SysfontMeta): u64
contract sysfont_parse_sfnt
    inputs    abi.arg0, abi.arg1, abi.arg2
    outputs   abi.ret0
    clobbers  abi.volatile_gp, flags
    stack_max 512
    stack_net 0
end

// hydro: function sysfont_enumerate(filter_flags: u64, envp_or_null: **const u8, out_entries: *SysfontEntry, max_entries: usize): usize
contract sysfont_enumerate
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
    outputs   abi.ret0
    clobbers  abi.volatile_gp, abi.syscall_clobbers, flags
    stack_max 9216
    stack_net 0
end

// ---- Linux Internal Helper Contracts ----

contract _sysfont_is_reg_file
    inputs    abi.arg0
    outputs   abi.ret0
    clobbers  abi.volatile_gp, abi.syscall_clobbers, flags
    stack_max 256
    stack_net 0
end

contract _sysfont_is_ttf_or_ttc
    inputs    abi.arg0
    outputs   abi.ret0
    clobbers  abi.volatile_gp, flags
    stack_max 64
    stack_net 0
end

contract _sysfont_is_font_ext
    inputs    abi.arg0
    outputs   abi.ret0
    clobbers  abi.volatile_gp, flags
    stack_max 64
    stack_net 0
end

contract _sysfont_span_eq_cstr
    inputs    abi.arg0, abi.arg1, abi.arg2
    outputs   abi.ret0
    clobbers  abi.volatile_gp, flags
    stack_max 0
    stack_net 0
end

contract _sysfont_span_eq_cstr_ci
    inputs    abi.arg0, abi.arg1, abi.arg2
    outputs   abi.ret0
    clobbers  abi.volatile_gp, flags
    stack_max 0
    stack_net 0
end

contract _sysfont_conf_cmp
    inputs    abi.arg0, abi.arg1
    outputs   abi.ret0
    clobbers  abi.volatile_gp, flags
    stack_max 64
    stack_net 0
end

contract _sysfont_score_face
    inputs    abi.arg0
    outputs   abi.ret0, abi.ret1
    clobbers  abi.volatile_gp, flags
    stack_max 96
    stack_net 0
end

contract _sysfont_scan_roots
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4
    outputs   abi.ret0
    clobbers  abi.volatile_gp, abi.syscall_clobbers, flags
    stack_max 4800
    stack_net 0
end

contract _sysfont_try_fc_file
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5
    outputs   abi.ret0
    clobbers  abi.volatile_gp, abi.syscall_clobbers, flags
    stack_max 5120
    stack_net 0
end

contract _sysfont_be16
    inputs    abi.arg0
    outputs   abi.ret0
    clobbers  abi.t0, flags
    stack_max 0
    stack_net 0
end

contract _sysfont_be32
    inputs    abi.arg0
    outputs   abi.ret0
    clobbers  abi.t0, abi.t1, flags
    stack_max 0
    stack_net 0
end

contract _sysfont_parse_post
    inputs    abi.arg0, abi.arg1, abi.arg2
    outputs   none
    clobbers  abi.volatile_gp, flags
    stack_max 64
    stack_net 0
end

contract _sysfont_parse_os2
    inputs    abi.arg0, abi.arg1, abi.arg2
    outputs   none
    clobbers  abi.volatile_gp, flags
    stack_max 64
    stack_net 0
end

contract _sysfont_parse_name_buf
    inputs    abi.arg0, abi.arg1, abi.arg2
    outputs   none
    clobbers  abi.volatile_gp, flags
    stack_max 256
    stack_net 0
end

contract _sysfont_read_file_meta
    inputs    abi.arg0, abi.arg1
    outputs   abi.ret0
    clobbers  abi.volatile_gp, abi.syscall_clobbers, flags
    stack_max 4352
    stack_net 0
end

contract _sysfont_fallback_stem
    inputs    abi.arg0, abi.arg1, abi.arg2
    outputs   none
    clobbers  abi.volatile_gp, flags
    stack_max 64
    stack_net 0
end

contract _sysfont_enum_dir
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4
    outputs   abi.ret0
    clobbers  abi.volatile_gp, abi.syscall_clobbers, flags
    stack_max 8448
    stack_net 0
end

end

region text

if_abi win64

if_arch aarch64

// ---- Windows ARM64 (win64_a64) Implementation ----

// _sf_w_eq_ci(x0=a, x1=b) -> x0=1 if ASCII case-insensitive equal, else 0
align 4
_sf_w_eq_ci:
    cbz x0, .weq_no
    cbz x1, .weq_no
    mov x9, 0
.weq_lp:
    ldrb w10, [x0, x9]
    ldrb w11, [x1, x9]
    sub w12, w10, 'A'
    cmp w12, 25
    b.hi .weq_c1
    add w10, w10, 32
.weq_c1:
    sub w12, w11, 'A'
    cmp w12, 25
    b.hi .weq_c2
    add w11, w11, 32
.weq_c2:
    cmp w10, w11
    b.ne .weq_no
    cbz w10, .weq_yes
    add x9, x9, 1
    b .weq_lp
.weq_yes:
    mov x0, 1
    ret
.weq_no:
    mov x0, 0
    ret

// _sf_w_contains_ci(x0=hay, x1=needle) -> x0=1 if hay contains needle (ASCII ci), else 0
align 4
_sf_w_contains_ci:
    cbz x0, .wcnt_no
    cbz x1, .wcnt_no
    ldrb w9, [x1]
    cbz w9, .wcnt_yes
.wcnt_outer:
    ldrb w9, [x0]
    cbz w9, .wcnt_no
    mov x10, 0
.wcnt_inner:
    ldrb w11, [x1, x10]
    cbz w11, .wcnt_yes
    ldrb w12, [x0, x10]
    cbz w12, .wcnt_no
    sub w13, w11, 'A'
    cmp w13, 25
    b.hi .wcnt_c1
    add w11, w11, 32
.wcnt_c1:
    sub w13, w12, 'A'
    cmp w13, 25
    b.hi .wcnt_c2
    add w12, w12, 32
.wcnt_c2:
    cmp w11, w12
    b.ne .wcnt_next
    add x10, x10, 1
    b .wcnt_inner
.wcnt_next:
    add x0, x0, 1
    b .wcnt_outer
.wcnt_yes:
    mov x0, 1
    ret
.wcnt_no:
    mov x0, 0
    ret

// _sf_w_copy_z(x0=dst, x1=src, x2=cap) -> x0=copied len (excl NUL)
align 4
_sf_w_copy_z:
    cbz x0, .wcp_zero
    cbz x2, .wcp_zero
    cbz x1, .wcp_empty
    sub x9, x2, 1
    mov x10, 0
.wcp_lp:
    cmp x10, x9
    b.hs .wcp_done
    ldrb w11, [x1, x10]
    cbz w11, .wcp_done
    strb w11, [x0, x10]
    add x10, x10, 1
    b .wcp_lp
.wcp_done:
    strb wzr, [x0, x10]
    mov x0, x10
    ret
.wcp_empty:
    strb wzr, [x0]
.wcp_zero:
    mov x0, 0
    ret

// _sf_w_is_font_ext(x0=name) -> x0=1 if ends with .ttf, .otf, or .ttc (ci)
align 4
_sf_w_is_font_ext:
    cbz x0, .wext_no
    mov x9, 0
.wext_len:
    ldrb w10, [x0, x9]
    cbz w10, .wext_chk
    add x9, x9, 1
    b .wext_len
.wext_chk:
    cmp x9, 4
    b.lo .wext_no
    sub x10, x9, 4
    add x10, x0, x10
    ldrb w11, [x10, 0]
    cmp w11, '.'
    b.ne .wext_no
    ldrb w11, [x10, 1]
    orr w11, w11, 32
    ldrb w12, [x10, 2]
    orr w12, w12, 32
    ldrb w13, [x10, 3]
    orr w13, w13, 32
    cmp w12, 't'
    b.ne .wext_no
    cmp w11, 't'
    b.eq .wext_t
    cmp w11, 'o'
    b.ne .wext_no
    cmp w13, 'f'
    b.eq .wext_yes
    b .wext_no
.wext_t:
    cmp w13, 'f'
    b.eq .wext_yes
    cmp w13, 'c'
    b.eq .wext_yes
.wext_no:
    mov x0, 0
    ret
.wext_yes:
    mov x0, 1
    ret

// _sf_w_utf16be_to_utf8(x0=src, x1=src_bytes, x2=dst, x3=dst_cap) -> x0=bytes_written
align 4
_sf_w_utf16be_to_utf8:
    cbz x0, .wu16_zero
    cbz x1, .wu16_zero
    cbz x2, .wu16_zero
    cbz x3, .wu16_zero
    frame save x29, x30, x19, x20, x21, x22, x23, align 16
        mov x19, x0                     // src
        mov x20, x1                     // rem
        mov x21, x2                     // dst
        mov x22, x3                     // cap
        mov x23, 0                      // written

        // Strip single leading BE BOM (0xFE 0xFF)
        cmp x20, 2
        b.lo .wu16_lp
        ldrb w9, [x19, 0]
        ldrb w10, [x19, 1]
        lsl w9, w9, 8
        orr w9, w9, w10
        movi x10, 0xFEFF
        cmp w9, w10
        b.ne .wu16_lp
        add x19, x19, 2
        sub x20, x20, 2

    .wu16_lp:
        cbz x20, .wu16_done
        cmp x20, 1
        b.eq .wu16_odd
        ldrb w9, [x19, 0]
        ldrb w10, [x19, 1]
        lsl w9, w9, 8
        orr w9, w9, w10                 // u1
        add x19, x19, 2
        sub x20, x20, 2

        // Check surrogate range 0xD800..0xDFFF
        lsr w10, w9, 11
        cmp w10, 0x1B
        b.ne .wu16_enc
        // High surrogate 0xD800..0xDBFF?
        lsr w10, w9, 10
        cmp w10, 0x36
        b.ne .wu16_fffd
        cmp x20, 2
        b.lo .wu16_fffd
        ldrb w11, [x19, 0]
        ldrb w12, [x19, 1]
        lsl w11, w11, 8
        orr w11, w11, w12               // u2
        lsr w12, w11, 10
        cmp w12, 0x37
        b.ne .wu16_fffd
        add x19, x19, 2
        sub x20, x20, 2
        movi x12, 0x3FF
        and w9, w9, w12
        and w11, w11, w12
        lsl w9, w9, 10
        orr w9, w9, w11
        movi x12, 0x10000
        add w9, w9, w12
        b .wu16_enc
    .wu16_odd:
        mov x20, 0
    .wu16_fffd:
        movi x9, 0xFFFD
    .wu16_enc:
        // Encode codepoint w9 into dst[x23..x22)
        cmp w9, 0x80
        b.hs .wu16_2b
        sub x10, x22, x23
        cmp x10, 1
        b.lo .wu16_done
        strb w9, [x21, x23]
        add x23, x23, 1
        b .wu16_lp
    .wu16_2b:
        cmp w9, 0x800
        b.hs .wu16_3b
        sub x10, x22, x23
        cmp x10, 2
        b.lo .wu16_done
        lsr w11, w9, 6
        orr w11, w11, 0xC0
        strb w11, [x21, x23]
        add x23, x23, 1
        and w11, w9, 0x3F
        orr w11, w11, 0x80
        strb w11, [x21, x23]
        add x23, x23, 1
        b .wu16_lp
    .wu16_3b:
        movi x10, 0x10000
        cmp w9, w10
        b.hs .wu16_4b
        sub x10, x22, x23
        cmp x10, 3
        b.lo .wu16_done
        lsr w11, w9, 12
        orr w11, w11, 0xE0
        strb w11, [x21, x23]
        add x23, x23, 1
        lsr w11, w9, 6
        and w11, w11, 0x3F
        orr w11, w11, 0x80
        strb w11, [x21, x23]
        add x23, x23, 1
        and w11, w9, 0x3F
        orr w11, w11, 0x80
        strb w11, [x21, x23]
        add x23, x23, 1
        b .wu16_lp
    .wu16_4b:
        sub x10, x22, x23
        cmp x10, 4
        b.lo .wu16_done
        lsr w11, w9, 18
        orr w11, w11, 0xF0
        strb w11, [x21, x23]
        add x23, x23, 1
        lsr w11, w9, 12
        and w11, w11, 0x3F
        orr w11, w11, 0x80
        strb w11, [x21, x23]
        add x23, x23, 1
        lsr w11, w9, 6
        and w11, w11, 0x3F
        orr w11, w11, 0x80
        strb w11, [x21, x23]
        add x23, x23, 1
        and w11, w9, 0x3F
        orr w11, w11, 0x80
        strb w11, [x21, x23]
        add x23, x23, 1
        b .wu16_lp
    .wu16_done:
        mov x0, x23
    end
    ret
.wu16_zero:
    mov x0, 0
    ret

// _sf_w_parse_post(x0=buf, x1=len, x2=out_meta)
align 4
_sf_w_parse_post:
    cmp x1, 16
    b.lo .wpp_ret
    ldrb w9, [x0, 12]
    ldrb w10, [x0, 13]
    ldrb w11, [x0, 14]
    ldrb w12, [x0, 15]
    orr w9, w9, w10
    orr w9, w9, w11
    orr w9, w9, w12
    ldr w10, [x2, SysfontMeta.flags]
    orr w10, w10, SYSFONT_FLAG_MONO_KNOWN
    cbz w9, .wpp_st
    orr w10, w10, SYSFONT_FLAG_MONO
.wpp_st:
    str w10, [x2, SysfontMeta.flags]
.wpp_ret:
    ret

// _sf_w_parse_os2(x0=buf, x1=len, x2=out_meta)
align 4
_sf_w_parse_os2:
    cmp x1, 64
    b.lo .wpo_ret
    ldr w9, [x2, SysfontMeta.flags]
    // usWeightClass at +4 (BE u16)
    ldrb w10, [x0, 4]
    ldrb w11, [x0, 5]
    lsl w10, w10, 8
    orr w10, w10, w11
    cmp w10, 600
    b.lo .wpo_pan
    orr w9, w9, SYSFONT_FLAG_BOLD
.wpo_pan:
    ldrb w10, [x0, 35]
    cmp w10, 9
    b.ne .wpo_pan_prop
    orr w9, w9, SYSFONT_FLAG_MONO
    orr w9, w9, SYSFONT_FLAG_MONO_KNOWN
    b .wpo_sel
.wpo_pan_prop:
    cmp w10, 2
    b.lo .wpo_sel
    cmp w10, 8
    b.hi .wpo_sel
    orr w9, w9, SYSFONT_FLAG_MONO_KNOWN
.wpo_sel:
    ldrb w10, [x0, 62]
    ldrb w11, [x0, 63]
    lsl w10, w10, 8
    orr w10, w10, w11
    tst w10, 1
    b.eq .wpo_sel_b
    orr w9, w9, SYSFONT_FLAG_ITALIC
.wpo_sel_b:
    tst w10, 32
    b.eq .wpo_st
    orr w9, w9, SYSFONT_FLAG_BOLD
.wpo_st:
    str w9, [x2, SysfontMeta.flags]
.wpo_ret:
    ret

// _sf_w_parse_name(x0=buf, x1=len, x2=out_meta)
align 4
_sf_w_parse_name:
    cmp x1, 6
    b.lo .wpn_early
    frame save x29, x30, x19, x20, x21, x22, x23, x24, locals(fp: u64, fo: u64, fl: u64, fu: u64, sp_: u64, so: u64, sl: u64, su: u64), align 16
        mov x19, x0                     // buf
        mov x20, x1                     // len
        mov x21, x2                     // meta
        str xzr, [sp, frame.fp]
        str xzr, [sp, frame.fo]
        str xzr, [sp, frame.fl]
        str xzr, [sp, frame.fu]
        str xzr, [sp, frame.sp_]
        str xzr, [sp, frame.so]
        str xzr, [sp, frame.sl]
        str xzr, [sp, frame.su]

        ldrb w9, [x19, 2]
        ldrb w10, [x19, 3]
        lsl x22, x9, 8
        orr x22, x22, x10               // count
        ldrb w9, [x19, 4]
        ldrb w10, [x19, 5]
        lsl x23, x9, 8
        orr x23, x23, x10               // stringOffset

        cmp x23, x20
        b.hi .wpn_done
        lsl x9, x22, 3
        lsl x10, x22, 2
        add x9, x9, x10
        add x9, x9, 6
        cmp x9, x20
        b.hi .wpn_done

        mov x24, 0
    .wpn_lp:
        cmp x24, x22
        b.hs .wpn_decode
        lsl x9, x24, 3
        lsl x10, x24, 2
        add x9, x9, x10
        add x9, x9, 6
        add x9, x19, x9                 // rec ptr

        // slen (+8), soff (+10)
        ldrb w10, [x9, 8]
        ldrb w11, [x9, 9]
        lsl x10, x10, 8
        orr x10, x10, x11               // slen
        cbz x10, .wpn_next
        ldrb w11, [x9, 10]
        ldrb w12, [x9, 11]
        lsl x11, x11, 8
        orr x11, x11, x12               // soff
        add x11, x11, x23               // abs_off
        add x12, x11, x10               // abs_end
        cmp x12, x20
        b.hi .wpn_next

        // plat (+0), enc (+2), lang (+4), nid (+6)
        ldrb w12, [x9, 0]
        ldrb w13, [x9, 1]
        lsl w12, w12, 8
        orr w12, w12, w13               // plat
        ldrb w13, [x9, 2]
        ldrb w14, [x9, 3]
        lsl w13, w13, 8
        orr w13, w13, w14               // enc
        ldrb w14, [x9, 4]
        ldrb w15, [x9, 5]
        lsl w14, w14, 8
        orr w14, w14, w15               // lang

        mov x15, 0                      // bonus
        mov x16, 0                      // is_u16
        cmp w12, 3
        b.ne .wpn_p0
        cmp w13, 1
        b.eq .wpn_p3_ok
        cmp w13, 10
        b.ne .wpn_next
    .wpn_p3_ok:
        mov x16, 1
        mov x15, 20
        movi x17, 0x0409
        cmp w14, w17
        b.ne .wpn_nid
        mov x15, 30
        b .wpn_nid
    .wpn_p0:
        cbnz w12, .wpn_p1
        mov x16, 1
        mov x15, 15
        b .wpn_nid
    .wpn_p1:
        cmp w12, 1
        b.ne .wpn_next
        cbnz w13, .wpn_next
        mov x15, 5
        cbnz w14, .wpn_nid
        mov x15, 10
    .wpn_nid:
        ldrb w12, [x9, 6]
        ldrb w13, [x9, 7]
        lsl w12, w12, 8
        orr w12, w12, w13               // nid
        cmp w12, 16
        b.eq .wpn_fam16
        cmp w12, 1
        b.eq .wpn_fam1
        cmp w12, 17
        b.eq .wpn_sub17
        cmp w12, 2
        b.eq .wpn_sub2
        b .wpn_next
    .wpn_fam16:
        add x15, x15, 100
        b .wpn_upd_fam
    .wpn_fam1:
        add x15, x15, 50
    .wpn_upd_fam:
        ldr x17, [sp, frame.fp]
        cmp x15, x17
        b.ls .wpn_next
        str x15, [sp, frame.fp]
        str x11, [sp, frame.fo]
        str x10, [sp, frame.fl]
        str x16, [sp, frame.fu]
        b .wpn_next
    .wpn_sub17:
        add x15, x15, 100
        b .wpn_upd_sub
    .wpn_sub2:
        add x15, x15, 50
    .wpn_upd_sub:
        ldr x17, [sp, frame.sp_]
        cmp x15, x17
        b.ls .wpn_next
        str x15, [sp, frame.sp_]
        str x11, [sp, frame.so]
        str x10, [sp, frame.sl]
        str x16, [sp, frame.su]
    .wpn_next:
        add x24, x24, 1
        b .wpn_lp

    .wpn_decode:
        ldr x9, [sp, frame.fp]
        cbz x9, .wpn_dec_sub
        ldr x10, [sp, frame.fu]
        ldr x0, [sp, frame.fo]
        add x0, x19, x0
        ldr x1, [sp, frame.fl]
        cbz x10, .wpn_fam_mac
        mov x2, x21
        mov x3, 127
        bl _sf_w_utf16be_to_utf8
        strb wzr, [x21, x0]
        b .wpn_dec_sub
    .wpn_fam_mac:
        cmp x1, 127
        b.ls .wpn_fm_lp_init
        mov x1, 127
    .wpn_fm_lp_init:
        mov x9, 0
    .wpn_fm_lp:
        cmp x9, x1
        b.hs .wpn_fm_done
        ldrb w10, [x0, x9]
        cmp w10, 128
        b.lo .wpn_fm_st
        mov w10, '?'
    .wpn_fm_st:
        strb w10, [x21, x9]
        add x9, x9, 1
        b .wpn_fm_lp
    .wpn_fm_done:
        strb wzr, [x21, x1]

    .wpn_dec_sub:
        ldr x9, [sp, frame.sp_]
        cbz x9, .wpn_done
        ldr x10, [sp, frame.su]
        ldr x0, [sp, frame.so]
        add x0, x19, x0
        ldr x1, [sp, frame.sl]
        add x2, x21, SysfontMeta.subfamily
        cbz x10, .wpn_sub_mac
        mov x3, 63
        bl _sf_w_utf16be_to_utf8
        add x9, x21, SysfontMeta.subfamily
        strb wzr, [x9, x0]
        b .wpn_sub_flg
    .wpn_sub_mac:
        cmp x1, 63
        b.ls .wpn_sm_lp_init
        mov x1, 63
    .wpn_sm_lp_init:
        mov x9, 0
    .wpn_sm_lp:
        cmp x9, x1
        b.hs .wpn_sm_done
        ldrb w10, [x0, x9]
        cmp w10, 128
        b.lo .wpn_sm_st
        mov w10, '?'
    .wpn_sm_st:
        strb w10, [x2, x9]
        add x9, x9, 1
        b .wpn_sm_lp
    .wpn_sm_done:
        strb wzr, [x2, x1]
    .wpn_sub_flg:
        add x0, x21, SysfontMeta.subfamily
        addr x1, _sf_w_tok_bold
        bl _sf_w_contains_ci
        cbz x0, .wpn_sub_it
        ldr w9, [x21, SysfontMeta.flags]
        orr w9, w9, SYSFONT_FLAG_BOLD
        str w9, [x21, SysfontMeta.flags]
    .wpn_sub_it:
        add x0, x21, SysfontMeta.subfamily
        addr x1, _sf_w_tok_italic
        bl _sf_w_contains_ci
        cbnz x0, .wpn_set_it
        add x0, x21, SysfontMeta.subfamily
        addr x1, _sf_w_tok_oblique
        bl _sf_w_contains_ci
        cbz x0, .wpn_done
    .wpn_set_it:
        ldr w9, [x21, SysfontMeta.flags]
        orr w9, w9, SYSFONT_FLAG_ITALIC
        str w9, [x21, SysfontMeta.flags]
    .wpn_done:
    end
.wpn_early:
    ret

// sysfont_parse_sfnt(x0=buf, x1=buf_len, x2=out_meta) -> x0=1/0
align 4
sysfont_parse_sfnt:
    cbz x0, .wpsf_zero
    cbz x2, .wpsf_zero
    strb wzr, [x2, SysfontMeta.family]
    strb wzr, [x2, SysfontMeta.subfamily]
    str wzr, [x2, SysfontMeta.flags]
    str wzr, [x2, SysfontMeta.ttc_count]
    cmp x1, 12
    b.lo .wpsf_zero

    frame save x29, x30, x19, x20, x21, x22, x23, x24, locals(noff: u64, nlen: u64, ttc_c: u64), align 16
        mov x19, x0                     // buf
        mov x20, x1                     // blen
        mov x21, x2                     // meta
        str xzr, [sp, frame.noff]
        str xzr, [sp, frame.nlen]
        mov x9, 1
        str x9, [sp, frame.ttc_c]
        mov x22, 0                      // sfnt_base

        // Read tag0 BE32
        ldrb w9, [x19, 0]
        ldrb w10, [x19, 1]
        ldrb w11, [x19, 2]
        ldrb w12, [x19, 3]
        lsl w9, w9, 24
        orr w9, w9, w10, lsl 16
        orr w9, w9, w11, lsl 8
        orr w9, w9, w12

        movi x10, 0x74746366            // 'ttcf'
        cmp w9, w10
        b.ne .wpsf_chk_ver
        cmp x20, 16
        b.lo .wpsf_fail
        ldrb w9, [x19, 8]
        ldrb w10, [x19, 9]
        ldrb w11, [x19, 10]
        ldrb w12, [x19, 11]
        lsl w9, w9, 24
        orr w9, w9, w10, lsl 16
        orr w9, w9, w11, lsl 8
        orr w9, w9, w12
        cbz w9, .wpsf_fail
        str x9, [sp, frame.ttc_c]
        ldrb w9, [x19, 12]
        ldrb w10, [x19, 13]
        ldrb w11, [x19, 14]
        ldrb w12, [x19, 15]
        lsl w9, w9, 24
        orr w9, w9, w10, lsl 16
        orr w9, w9, w11, lsl 8
        orr w9, w9, w12
        mov x22, x9
        add x10, x22, 12
        cmp x10, x20
        b.hi .wpsf_fail
        add x13, x19, x22
        ldrb w9, [x13, 0]
        ldrb w10, [x13, 1]
        ldrb w11, [x13, 2]
        ldrb w12, [x13, 3]
        lsl w9, w9, 24
        orr w9, w9, w10, lsl 16
        orr w9, w9, w11, lsl 8
        orr w9, w9, w12

    .wpsf_chk_ver:
        movi x10, 0x00010000
        cmp w9, w10
        b.eq .wpsf_ver_ok
        movi x10, 0x4F54544F            // 'OTTO'
        cmp w9, w10
        b.eq .wpsf_ver_ok
        movi x10, 0x74727565            // 'true'
        cmp w9, w10
        b.ne .wpsf_fail
    .wpsf_ver_ok:
        add x13, x19, x22
        ldrb w9, [x13, 4]
        ldrb w10, [x13, 5]
        lsl x23, x9, 8
        orr x23, x23, x10               // ntbl
        lsl x9, x23, 4
        add x9, x9, x22
        add x9, x9, 12
        cmp x9, x20
        b.hi .wpsf_fail
        ldr x9, [sp, frame.ttc_c]
        str w9, [x21, SysfontMeta.ttc_count]

        mov x24, 0
    .wpsf_lp:
        cmp x24, x23
        b.hs .wpsf_name
        lsl x9, x24, 4
        add x9, x9, x22
        add x9, x9, 12
        add x13, x19, x9                // rec
        ldrb w9, [x13, 8]
        ldrb w10, [x13, 9]
        ldrb w11, [x13, 10]
        ldrb w12, [x13, 11]
        lsl w9, w9, 24
        orr w9, w9, w10, lsl 16
        orr w9, w9, w11, lsl 8
        orr w9, w9, w12                 // toff
        ldrb w14, [x13, 12]
        ldrb w15, [x13, 13]
        ldrb w16, [x13, 14]
        ldrb w17, [x13, 15]
        lsl w14, w14, 24
        orr w14, w14, w15, lsl 16
        orr w14, w14, w16, lsl 8
        orr w14, w14, w17               // tlen
        add x15, x9, x14
        cmp x15, x20
        b.hi .wpsf_next
        ldrb w10, [x13, 0]
        ldrb w11, [x13, 1]
        ldrb w12, [x13, 2]
        ldrb w15, [x13, 3]
        lsl w10, w10, 24
        orr w10, w10, w11, lsl 16
        orr w10, w10, w12, lsl 8
        orr w10, w10, w15               // tag
        movi x11, 0x706F7374            // 'post'
        cmp w10, w11
        b.ne .wpsf_t_os2
        add x0, x19, x9
        mov x1, x14
        mov x2, x21
        bl _sf_w_parse_post
        b .wpsf_next
    .wpsf_t_os2:
        movi x11, 0x4F532F32            // 'OS/2'
        cmp w10, w11
        b.ne .wpsf_t_name
        add x0, x19, x9
        mov x1, x14
        mov x2, x21
        bl _sf_w_parse_os2
        b .wpsf_next
    .wpsf_t_name:
        movi x11, 0x6E616D65            // 'name'
        cmp w10, w11
        b.ne .wpsf_next
        str x9, [sp, frame.noff]
        str x14, [sp, frame.nlen]
    .wpsf_next:
        add x24, x24, 1
        b .wpsf_lp

    .wpsf_name:
        ldr x1, [sp, frame.nlen]
        cmp x1, 6
        b.lo .wpsf_ok
        ldr x0, [sp, frame.noff]
        add x0, x19, x0
        mov x2, x21
        bl _sf_w_parse_name
    .wpsf_ok:
        mov x0, 1
        b .wpsf_ret
    .wpsf_fail:
        mov x0, 0
    .wpsf_ret:
    end
    ret
.wpsf_zero:
    mov x0, 0
    ret

// _sf_w_read_file_meta(x0=path, x1=out_meta) -> x0=1/0
align 4
_sf_w_read_file_meta:
    cbz x0, .wrfm_zero
    cbz x1, .wrfm_zero
    strb wzr, [x1, SysfontMeta.family]
    strb wzr, [x1, SysfontMeta.subfamily]
    str wzr, [x1, SysfontMeta.flags]
    str wzr, [x1, SysfontMeta.ttc_count]

    frame save x29, x30, x19, x20, x21, x22, x23, x24, locals(buf: u8[3072], po: u64, pl: u64, oo: u64, ol: u64, no: u64, nl: u64, ttc_c: u64), align 16
        mov x19, x1                     // meta
        str xzr, [sp, frame.po]
        str xzr, [sp, frame.pl]
        str xzr, [sp, frame.oo]
        str xzr, [sp, frame.ol]
        str xzr, [sp, frame.no]
        str xzr, [sp, frame.nl]
        mov x9, 1
        str x9, [sp, frame.ttc_c]

        movi x1, w32.GENERIC_READ
        mov x2, w32.OPEN_EXISTING
        movi x3, w32.FILE_ATTRIBUTE_NORMAL
        bl wfs.fs_open
        cmn x0, 1
        b.eq .wrfm_fail_noh
        mov x20, x0                     // handle

        bl wfs.fs_file_size
        cmp x0, 12
        b.lt .wrfm_close_fail
        mov x21, x0                     // fsz

        mov x0, x20
        add x1, sp, frame.buf
        movi x2, 2048
        cmp x21, x2
        csel x2, x21, x2, lo
        mov x3, 0
        bl wfs.fs_pread
        cmp x0, 12
        b.lt .wrfm_close_fail
        mov x22, x0                     // nread
        mov x23, 0                      // sfnt_rel

        add x13, sp, frame.buf
        ldrb w9, [x13, 0]
        ldrb w10, [x13, 1]
        ldrb w11, [x13, 2]
        ldrb w12, [x13, 3]
        lsl w9, w9, 24
        orr w9, w9, w10, lsl 16
        orr w9, w9, w11, lsl 8
        orr w9, w9, w12
        movi x10, 0x74746366
        cmp w9, w10
        b.ne .wrfm_ver
        cmp x22, 16
        b.lo .wrfm_close_fail
        ldrb w9, [x13, 8]
        ldrb w10, [x13, 9]
        ldrb w11, [x13, 10]
        ldrb w12, [x13, 11]
        lsl w9, w9, 24
        orr w9, w9, w10, lsl 16
        orr w9, w9, w11, lsl 8
        orr w9, w9, w12
        cbz w9, .wrfm_close_fail
        str x9, [sp, frame.ttc_c]
        ldrb w9, [x13, 12]
        ldrb w10, [x13, 13]
        ldrb w11, [x13, 14]
        ldrb w12, [x13, 15]
        lsl w9, w9, 24
        orr w9, w9, w10, lsl 16
        orr w9, w9, w11, lsl 8
        orr w9, w9, w12                 // face0_off
        add x10, x9, 12
        cmp x10, x21
        b.hi .wrfm_close_fail
        cmp x10, x22
        b.hi .wrfm_ttc_read
        mov x23, x9
        add x13, x13, x23
        b .wrfm_ttc_ldver
    .wrfm_ttc_read:
        mov x0, x20
        add x1, sp, frame.buf
        movi x2, 2048
        mov x3, x9
        bl wfs.fs_pread
        cmp x0, 12
        b.lt .wrfm_close_fail
        mov x22, x0
        mov x23, 0
        add x13, sp, frame.buf
    .wrfm_ttc_ldver:
        ldrb w9, [x13, 0]
        ldrb w10, [x13, 1]
        ldrb w11, [x13, 2]
        ldrb w12, [x13, 3]
        lsl w9, w9, 24
        orr w9, w9, w10, lsl 16
        orr w9, w9, w11, lsl 8
        orr w9, w9, w12
    .wrfm_ver:
        movi x10, 0x00010000
        cmp w9, w10
        b.eq .wrfm_vok
        movi x10, 0x4F54544F
        cmp w9, w10
        b.eq .wrfm_vok
        movi x10, 0x74727565
        cmp w9, w10
        b.ne .wrfm_close_fail
    .wrfm_vok:
        add x13, sp, frame.buf
        add x13, x13, x23
        ldrb w9, [x13, 4]
        ldrb w10, [x13, 5]
        lsl x24, x9, 8
        orr x24, x24, x10               // ntbl
        sub x9, x22, x23
        sub x9, x9, 12
        lsr x9, x9, 4
        cmp x24, x9
        csel x24, x24, x9, lo
        ldr x9, [sp, frame.ttc_c]
        str w9, [x19, SysfontMeta.ttc_count]

        add x13, x13, 12                // first rec
        mov x8, 0
    .wrfm_dir:
        cmp x8, x24
        b.hs .wrfm_tables
        ldrb w9, [x13, 8]
        ldrb w10, [x13, 9]
        ldrb w11, [x13, 10]
        ldrb w12, [x13, 11]
        lsl w9, w9, 24
        orr w9, w9, w10, lsl 16
        orr w9, w9, w11, lsl 8
        orr w9, w9, w12                 // toff
        ldrb w14, [x13, 12]
        ldrb w15, [x13, 13]
        ldrb w16, [x13, 14]
        ldrb w17, [x13, 15]
        lsl w14, w14, 24
        orr w14, w14, w15, lsl 16
        orr w14, w14, w16, lsl 8
        orr w14, w14, w17               // tlen
        add x15, x9, x14
        cmp x15, x21
        b.hi .wrfm_dnext
        ldrb w10, [x13, 0]
        ldrb w11, [x13, 1]
        ldrb w12, [x13, 2]
        ldrb w15, [x13, 3]
        lsl w10, w10, 24
        orr w10, w10, w11, lsl 16
        orr w10, w10, w12, lsl 8
        orr w10, w10, w15               // tag
        movi x11, 0x706F7374
        cmp w10, w11
        b.ne .wrfm_dos2
        str x9, [sp, frame.po]
        str x14, [sp, frame.pl]
        b .wrfm_dnext
    .wrfm_dos2:
        movi x11, 0x4F532F32
        cmp w10, w11
        b.ne .wrfm_dname
        str x9, [sp, frame.oo]
        str x14, [sp, frame.ol]
        b .wrfm_dnext
    .wrfm_dname:
        movi x11, 0x6E616D65
        cmp w10, w11
        b.ne .wrfm_dnext
        str x9, [sp, frame.no]
        str x14, [sp, frame.nl]
    .wrfm_dnext:
        add x13, x13, 16
        add x8, x8, 1
        b .wrfm_dir

    .wrfm_tables:
        ldr x9, [sp, frame.pl]
        cmp x9, 16
        b.lo .wrfm_os2
        mov x0, x20
        add x1, sp, frame.buf
        mov x2, 16
        ldr x3, [sp, frame.po]
        bl wfs.fs_pread
        cmp x0, 16
        b.lt .wrfm_os2
        mov x1, x0
        add x0, sp, frame.buf
        mov x2, x19
        bl _sf_w_parse_post
    .wrfm_os2:
        ldr x9, [sp, frame.ol]
        cmp x9, 64
        b.lo .wrfm_name
        mov x0, x20
        add x1, sp, frame.buf
        mov x2, 64
        ldr x3, [sp, frame.oo]
        bl wfs.fs_pread
        cmp x0, 64
        b.lt .wrfm_name
        mov x1, x0
        add x0, sp, frame.buf
        mov x2, x19
        bl _sf_w_parse_os2
    .wrfm_name:
        ldr x2, [sp, frame.nl]
        cmp x2, 6
        b.lo .wrfm_ok
        movi x9, 3072
        cmp x2, x9
        csel x2, x2, x9, lo
        mov x0, x20
        add x1, sp, frame.buf
        ldr x3, [sp, frame.no]
        bl wfs.fs_pread
        cmp x0, 6
        b.lt .wrfm_ok
        mov x1, x0
        add x0, sp, frame.buf
        mov x2, x19
        bl _sf_w_parse_name
    .wrfm_ok:
        mov x0, x20
        bl wfs.fs_close
        mov x0, 1
        b .wrfm_ret
    .wrfm_close_fail:
        mov x0, x20
        bl wfs.fs_close
    .wrfm_fail_noh:
        mov x0, 0
    .wrfm_ret:
    end
    ret
.wrfm_zero:
    mov x0, 0
    ret

// _sf_w_scan_dir_enum(x0=dir_path, x1=filter_flags, x2=out_entries, x3=state_ptr[cnt, max])
align 4
_sf_w_scan_dir_enum:
    frame save x29, x30, x19, x20, x21, x22, x23, x24, locals(fdata: w32.Win32FindDataA, meta: SysfontMeta, path_buf: u8[304], hfind: u64, dlen: u64, is_mono: u64, is_bold: u64), align 16
        mov x19, x0                     // dir_path
        mov x20, x1                     // filter_flags
        mov x21, x2                     // entries
        mov x22, x3                     // state_ptr

        // Build pattern = "<dir_path>\\*"
        add x0, sp, frame.path_buf
        mov x1, x19
        mov x2, 290
        bl _sf_w_copy_z
        cbz x0, .wsde_ret
        str x0, [sp, frame.dlen]
        add x9, sp, frame.path_buf
        mov w10, '\\'
        strb w10, [x9, x0]
        add x0, x0, 1
        mov w10, '*'
        strb w10, [x9, x0]
        add x0, x0, 1
        strb wzr, [x9, x0]

        add x0, sp, frame.path_buf
        add x1, sp, frame.fdata
        bl wfs.fs_find_first
        cmn x0, 1
        b.eq .wsde_ret
        str x0, [sp, frame.hfind]

    .wsde_lp:
        ldr w9, [sp, frame.fdata + w32.Win32FindDataA.file_attributes]
        tst w9, w32.FILE_ATTRIBUTE_DIRECTORY
        b.ne .wsde_next

        add x0, sp, frame.fdata + w32.Win32FindDataA.file_name
        bl _sf_w_is_font_ext
        cbz x0, .wsde_next

        // Build full path in path_buf: "<dir_path>\\<file_name>"
        ldr x9, [sp, frame.dlen]
        add x10, sp, frame.path_buf
        mov w11, '\\'
        strb w11, [x10, x9]
        add x9, x9, 1
        cmp x9, 255
        b.hs .wsde_next
        add x0, x10, x9
        add x1, sp, frame.fdata + w32.Win32FindDataA.file_name
        mov x2, 256
        sub x2, x2, x9
        bl _sf_w_copy_z
        ldr x9, [sp, frame.dlen]
        add x9, x9, 1
        add x9, x9, x0
        cmp x9, 255
        b.hs .wsde_next

        add x0, sp, frame.path_buf
        add x1, sp, frame.meta
        bl _sf_w_read_file_meta
        cbz x0, .wsde_next

        // Fallback family stem if SFNT name empty
        ldrb w9, [sp, frame.meta + SysfontMeta.family]
        cbnz w9, .wsde_mono
        add x0, sp, frame.meta + SysfontMeta.family
        add x1, sp, frame.fdata + w32.Win32FindDataA.file_name
        mov x2, 128
        bl _sf_w_copy_z
        // Truncate at '.' or '-'
        add x9, sp, frame.meta + SysfontMeta.family
        mov x10, 0
    .wsde_stem:
        ldrb w11, [x9, x10]
        cbz w11, .wsde_mono
        cmp w11, '.'
        b.eq .wsde_stem_cut
        cmp w11, '-'
        b.eq .wsde_stem_cut
        add x10, x10, 1
        b .wsde_stem
    .wsde_stem_cut:
        cbz x10, .wsde_mono
        strb wzr, [x9, x10]

    .wsde_mono:
        ldr w9, [sp, frame.meta + SysfontMeta.flags]
        tst w9, SYSFONT_FLAG_MONO_KNOWN
        b.eq .wsde_mono_heur
        tst w9, SYSFONT_FLAG_MONO
        cset x10, ne
        str x10, [sp, frame.is_mono]
        b .wsde_filter
    .wsde_mono_heur:
        add x0, sp, frame.meta + SysfontMeta.family
        addr x1, _sf_w_tok_mono
        bl _sf_w_contains_ci
        str x0, [sp, frame.is_mono]

    .wsde_filter:
        ldr x9, [sp, frame.is_mono]
        cmp x20, SYSFONT_FILTER_MONO
        b.ne .wsde_flt_p
        cbz x9, .wsde_next
        b .wsde_bold
    .wsde_flt_p:
        cmp x20, SYSFONT_FILTER_PROP
        b.ne .wsde_bold
        cbnz x9, .wsde_next

    .wsde_bold:
        ldr w9, [sp, frame.meta + SysfontMeta.flags]
        tst w9, SYSFONT_FLAG_BOLD
        b.ne .wsde_is_b
        add x0, sp, frame.fdata + w32.Win32FindDataA.file_name
        addr x1, _sf_w_tok_bold
        bl _sf_w_contains_ci
        str x0, [sp, frame.is_bold]
        b .wsde_dedup
    .wsde_is_b:
        mov x9, 1
        str x9, [sp, frame.is_bold]

    .wsde_dedup:
        ldr x23, [x22, 0]               // cur_cnt
        mov x24, 0
    .wsde_find_lp:
        cmp x24, x23
        b.hs .wsde_append
        movi x9, SysfontEntry.SIZE
        madd x0, x24, x9, x21
        add x1, sp, frame.meta + SysfontMeta.family
        bl _sf_w_eq_ci
        cbnz x0, .wsde_merge
        add x24, x24, 1
        b .wsde_find_lp

    .wsde_merge:
        movi x9, SysfontEntry.SIZE
        madd x24, x24, x9, x21
        ldr x9, [sp, frame.is_bold]
        ldr w10, [x24, SysfontEntry.flags]
        cbnz x9, .wsde_m_bold
        tst w10, SYSFONT_FLAG_HAS_REG
        b.ne .wsde_next
        orr w10, w10, SYSFONT_FLAG_HAS_REG
        str w10, [x24, SysfontEntry.flags]
        add x0, x24, SysfontEntry.reg_path
        add x1, sp, frame.path_buf
        mov x2, 256
        bl _sf_w_copy_z
        b .wsde_next
    .wsde_m_bold:
        tst w10, SYSFONT_FLAG_HAS_BOLD
        b.ne .wsde_next
        orr w10, w10, SYSFONT_FLAG_HAS_BOLD
        str w10, [x24, SysfontEntry.flags]
        add x0, x24, SysfontEntry.bold_path
        add x1, sp, frame.path_buf
        mov x2, 256
        bl _sf_w_copy_z
        b .wsde_next

    .wsde_append:
        ldr x9, [x22, 8]                // max_entries
        cmp x23, x9
        b.hs .wsde_next
        movi x9, SysfontEntry.SIZE
        madd x24, x23, x9, x21
        strb wzr, [x24, SysfontEntry.family]
        strb wzr, [x24, SysfontEntry.reg_path]
        strb wzr, [x24, SysfontEntry.bold_path]
        str wzr, [x24, SysfontEntry.ttc_index]

        ldr w9, [sp, frame.meta + SysfontMeta.flags]
        movi x10, SYSFONT_FLAG_MONO | SYSFONT_FLAG_MONO_KNOWN
        and w9, w9, w10
        ldr x10, [sp, frame.is_mono]
        cbz x10, .wsde_ap_b
        orr w9, w9, SYSFONT_FLAG_MONO
    .wsde_ap_b:
        ldr x10, [sp, frame.is_bold]
        cbnz x10, .wsde_ap_isb
        orr w9, w9, SYSFONT_FLAG_HAS_REG
        str w9, [x24, SysfontEntry.flags]
        add x0, x24, SysfontEntry.reg_path
        b .wsde_ap_cp
    .wsde_ap_isb:
        orr w9, w9, SYSFONT_FLAG_HAS_BOLD
        str w9, [x24, SysfontEntry.flags]
        add x0, x24, SysfontEntry.bold_path
    .wsde_ap_cp:
        add x1, sp, frame.path_buf
        mov x2, 256
        bl _sf_w_copy_z
        mov x0, x24
        add x1, sp, frame.meta + SysfontMeta.family
        mov x2, 128
        bl _sf_w_copy_z
        add x23, x23, 1
        str x23, [x22, 0]

    .wsde_next:
        ldr x0, [sp, frame.hfind]
        add x1, sp, frame.fdata
        bl wfs.fs_find_next
        cbnz x0, .wsde_lp

        ldr x0, [sp, frame.hfind]
        bl wfs.fs_find_close
    .wsde_ret:
    end
    ret

// sysfont_enumerate(x0=filter_flags, x1=envp_ignored, x2=out_entries, x3=max_entries) -> x0=count
align 4
sysfont_enumerate:
    cbz x2, .wse_zero
    cbz x3, .wse_zero
    frame save x29, x30, x19, x20, locals(dir_buf: u8[320], state: u64[2]), align 16
        mov x19, x0                     // filter_flags
        mov x20, x2                     // out_entries
        str xzr, [sp, frame.state]
        str x3, [sp, frame.state + 8]

        // 1. %LOCALAPPDATA%\Microsoft\Windows\Fonts
        addr x0, _sf_w_env_localappdata
        add x1, sp, frame.dir_buf
        mov x2, 260
        bl wproc.env_get
        cbz w0, .wse_sysdir
        cmp w0, 260
        b.hs .wse_sysdir
        add x9, sp, frame.dir_buf
        add x0, x9, x0
        addr x1, _sf_w_sub_ms_fonts
        mov x2, 60
        bl _sf_w_copy_z

        add x0, sp, frame.dir_buf
        mov x1, x19
        mov x2, x20
        add x3, sp, frame.state
        bl _sf_w_scan_dir_enum

    .wse_sysdir:
        // 2. C:\Windows\Fonts
        addr x0, _sf_w_sys_fonts
        mov x1, x19
        mov x2, x20
        add x3, sp, frame.state
        bl _sf_w_scan_dir_enum

        ldr x0, [sp, frame.state]
    end
    ret
.wse_zero:
    mov x0, 0
    ret

// _sf_w_scan_dir_resolve(x0=dir_path, x1=fam_cstr, x2=out_reg, x3=ctx[out_bold, cap]) -> x0=1/0
align 4
_sf_w_scan_dir_resolve:
    frame save x29, x30, x19, x20, x21, x22, x23, x24, locals(fdata: w32.Win32FindDataA, path_buf: u8[304], hfind: u64, dlen: u64), align 16
        mov x19, x0                     // dir_path
        mov x20, x1                     // fam_cstr
        mov x21, x2                     // out_reg
        mov x22, x3                     // ctx
        mov x23, 0                      // found_reg
        mov x24, 0                      // found_bold

        add x0, sp, frame.path_buf
        mov x1, x19
        mov x2, 290
        bl _sf_w_copy_z
        cbz x0, .wsdr_ret
        str x0, [sp, frame.dlen]
        add x9, sp, frame.path_buf
        mov w10, '\\'
        strb w10, [x9, x0]
        add x0, x0, 1
        mov w10, '*'
        strb w10, [x9, x0]
        add x0, x0, 1
        strb wzr, [x9, x0]

        add x0, sp, frame.path_buf
        add x1, sp, frame.fdata
        bl wfs.fs_find_first
        cmn x0, 1
        b.eq .wsdr_ret
        str x0, [sp, frame.hfind]

    .wsdr_lp:
        ldr w9, [sp, frame.fdata + w32.Win32FindDataA.file_attributes]
        tst w9, w32.FILE_ATTRIBUTE_DIRECTORY
        b.ne .wsdr_next
        add x0, sp, frame.fdata + w32.Win32FindDataA.file_name
        bl _sf_w_is_font_ext
        cbz x0, .wsdr_next

        add x0, sp, frame.fdata + w32.Win32FindDataA.file_name
        mov x1, x20
        bl _sf_w_contains_ci
        cbz x0, .wsdr_next

        // Build full path
        ldr x9, [sp, frame.dlen]
        add x10, sp, frame.path_buf
        mov w11, '\\'
        strb w11, [x10, x9]
        add x9, x9, 1
        ldr x12, [x22, 8]               // cap
        cmp x9, x12
        b.hs .wsdr_next
        add x0, x10, x9
        add x1, sp, frame.fdata + w32.Win32FindDataA.file_name
        mov x2, 304
        sub x2, x2, x9
        bl _sf_w_copy_z
        ldr x9, [sp, frame.dlen]
        add x9, x9, 1
        add x9, x9, x0
        add x9, x9, 1
        ldr x12, [x22, 8]
        cmp x9, x12
        b.hi .wsdr_next

        add x0, sp, frame.fdata + w32.Win32FindDataA.file_name
        addr x1, _sf_w_tok_bold
        bl _sf_w_contains_ci
        cbnz x0, .wsdr_bold
        cbnz x23, .wsdr_next
        mov x0, x21
        add x1, sp, frame.path_buf
        ldr x2, [x22, 8]
        bl _sf_w_copy_z
        mov x23, 1
        b .wsdr_next
    .wsdr_bold:
        cbnz x24, .wsdr_next
        ldr x0, [x22, 0]                // out_bold
        cbz x0, .wsdr_next
        add x1, sp, frame.path_buf
        ldr x2, [x22, 8]
        bl _sf_w_copy_z
        mov x24, 1
    .wsdr_next:
        ldr x0, [sp, frame.hfind]
        add x1, sp, frame.fdata
        bl wfs.fs_find_next
        cbnz x0, .wsdr_lp

        ldr x0, [sp, frame.hfind]
        bl wfs.fs_find_close
    .wsdr_ret:
        mov x0, x23
    end
    ret

// sysfont_resolve_win(x0=query_cstr, x1=out_reg_path, x2=out_bold_path, x3=cap) -> x0=1/0
align 4
sysfont_resolve_win:
    cbz x1, .wsrw_zero
    cbz x3, .wsrw_zero
    strb wzr, [x1]
    cbz x2, .wsrw_enter
    strb wzr, [x2]
.wsrw_enter:
    frame save x29, x30, x19, x20, x21, x22, x23, x24, locals(user_dir: u8[320], ctx: u64[2], has_udir: u64), align 16
        mov x19, x0                     // query
        mov x20, x1                     // out_reg
        mov x21, x2                     // out_bold
        str x2, [sp, frame.ctx]
        str x3, [sp, frame.ctx + 8]
        str xzr, [sp, frame.has_udir]

        // Default NULL or empty query to "monospace"
        cbz x19, .wsrw_def
        ldrb w9, [x19]
        cbnz w9, .wsrw_env
    .wsrw_def:
        addr x19, _sf_w_q_mono

    .wsrw_env:
        addr x0, _sf_w_env_localappdata
        add x1, sp, frame.user_dir
        mov x2, 260
        bl wproc.env_get
        cbz w0, .wsrw_classify
        cmp w0, 260
        b.hs .wsrw_classify
        add x9, sp, frame.user_dir
        add x0, x9, x0
        addr x1, _sf_w_sub_ms_fonts
        mov x2, 60
        bl _sf_w_copy_z
        mov x9, 1
        str x9, [sp, frame.has_udir]

    .wsrw_classify:
        mov x0, x19
        addr x1, _sf_w_q_mono
        bl _sf_w_eq_ci
        cbnz x0, .wsrw_mono
        mov x0, x19
        addr x1, _sf_w_q_sans
        bl _sf_w_eq_ci
        cbnz x0, .wsrw_sans
        mov x0, x19
        addr x1, _sf_w_q_serif
        bl _sf_w_eq_ci
        cbnz x0, .wsrw_serif

        // Explicit query
        mov x22, x19
        mov x23, 1
        b .wsrw_try_one

    .wsrw_mono:
        mov x24, 0
    .wsrw_m_lp:
        cmp x24, 5
        b.hs .wsrw_fail
        cmp x24, 0
        b.ne .wsrw_m1
        addr x22, _sf_w_fb_m0
        b .wsrw_m_go
    .wsrw_m1:
        cmp x24, 1
        b.ne .wsrw_m2
        addr x22, _sf_w_fb_m1
        b .wsrw_m_go
    .wsrw_m2:
        cmp x24, 2
        b.ne .wsrw_m3
        addr x22, _sf_w_fb_m2
        b .wsrw_m_go
    .wsrw_m3:
        cmp x24, 3
        b.ne .wsrw_m4
        addr x22, _sf_w_fb_m3
        b .wsrw_m_go
    .wsrw_m4:
        addr x22, _sf_w_fb_m4
    .wsrw_m_go:
        ldr x9, [sp, frame.has_udir]
        cbz x9, .wsrw_m_sys
        add x0, sp, frame.user_dir
        mov x1, x22
        mov x2, x20
        add x3, sp, frame.ctx
        bl _sf_w_scan_dir_resolve
        cbnz x0, .wsrw_found
    .wsrw_m_sys:
        addr x0, _sf_w_sys_fonts
        mov x1, x22
        mov x2, x20
        add x3, sp, frame.ctx
        bl _sf_w_scan_dir_resolve
        cbnz x0, .wsrw_found
        add x24, x24, 1
        b .wsrw_m_lp

    .wsrw_sans:
        mov x24, 0
    .wsrw_s_lp:
        cmp x24, 3
        b.hs .wsrw_fail
        cmp x24, 0
        b.ne .wsrw_s1
        addr x22, _sf_w_fb_s0
        b .wsrw_s_go
    .wsrw_s1:
        cmp x24, 1
        b.ne .wsrw_s2
        addr x22, _sf_w_fb_s1
        b .wsrw_s_go
    .wsrw_s2:
        addr x22, _sf_w_fb_s2
    .wsrw_s_go:
        ldr x9, [sp, frame.has_udir]
        cbz x9, .wsrw_s_sys
        add x0, sp, frame.user_dir
        mov x1, x22
        mov x2, x20
        add x3, sp, frame.ctx
        bl _sf_w_scan_dir_resolve
        cbnz x0, .wsrw_found
    .wsrw_s_sys:
        addr x0, _sf_w_sys_fonts
        mov x1, x22
        mov x2, x20
        add x3, sp, frame.ctx
        bl _sf_w_scan_dir_resolve
        cbnz x0, .wsrw_found
        add x24, x24, 1
        b .wsrw_s_lp

    .wsrw_serif:
        mov x24, 0
    .wsrw_r_lp:
        cmp x24, 3
        b.hs .wsrw_fail
        cmp x24, 0
        b.ne .wsrw_r1
        addr x22, _sf_w_fb_r0
        b .wsrw_r_go
    .wsrw_r1:
        cmp x24, 1
        b.ne .wsrw_r2
        addr x22, _sf_w_fb_r1
        b .wsrw_r_go
    .wsrw_r2:
        addr x22, _sf_w_fb_r2
    .wsrw_r_go:
        ldr x9, [sp, frame.has_udir]
        cbz x9, .wsrw_r_sys
        add x0, sp, frame.user_dir
        mov x1, x22
        mov x2, x20
        add x3, sp, frame.ctx
        bl _sf_w_scan_dir_resolve
        cbnz x0, .wsrw_found
    .wsrw_r_sys:
        addr x0, _sf_w_sys_fonts
        mov x1, x22
        mov x2, x20
        add x3, sp, frame.ctx
        bl _sf_w_scan_dir_resolve
        cbnz x0, .wsrw_found
        add x24, x24, 1
        b .wsrw_r_lp

    .wsrw_try_one:
        ldr x9, [sp, frame.has_udir]
        cbz x9, .wsrw_one_sys
        add x0, sp, frame.user_dir
        mov x1, x22
        mov x2, x20
        add x3, sp, frame.ctx
        bl _sf_w_scan_dir_resolve
        cbnz x0, .wsrw_found
    .wsrw_one_sys:
        addr x0, _sf_w_sys_fonts
        mov x1, x22
        mov x2, x20
        add x3, sp, frame.ctx
        bl _sf_w_scan_dir_resolve
        cbnz x0, .wsrw_found
        b .wsrw_fail

    .wsrw_found:
        cbz x21, .wsrw_ok
        ldrb w9, [x21]
        cbnz w9, .wsrw_ok
        mov x0, x21
        mov x1, x20
        ldr x2, [sp, frame.ctx + 8]
        bl _sf_w_copy_z
    .wsrw_ok:
        mov x0, 1
        b .wsrw_ret
    .wsrw_fail:
        mov x0, 0
    .wsrw_ret:
    end
    ret
.wsrw_zero:
    mov x0, 0
    ret

elseif_arch x86_64

// ---- Windows x86-64 (win64_x64) Implementation ----

// _sf_w_eq_ci(rcx=a, rdx=b) -> rax=1/0
align 16
_sf_w_eq_ci:
    test rcx, rcx
    jz .weq_x_no
    test rdx, rdx
    jz .weq_x_no
    xor r8d, r8d
.weq_x_lp:
    movzx eax, byte [rcx + r8]
    movzx r9d, byte [rdx + r8]
    lea r10d, [eax - 'A']
    cmp r10d, 25
    ja .weq_x_c1
    add eax, 32
.weq_x_c1:
    lea r10d, [r9d - 'A']
    cmp r10d, 25
    ja .weq_x_c2
    add r9d, 32
.weq_x_c2:
    cmp eax, r9d
    jne .weq_x_no
    test eax, eax
    jz .weq_x_yes
    inc r8
    jmp .weq_x_lp
.weq_x_yes:
    mov eax, 1
    ret
.weq_x_no:
    xor eax, eax
    ret

// _sf_w_contains_ci(rcx=hay, rdx=needle) -> rax=1/0
align 16
_sf_w_contains_ci:
    test rcx, rcx
    jz .wcnt_x_no
    test rdx, rdx
    jz .wcnt_x_no
    cmp byte [rdx], 0
    je .wcnt_x_yes
.wcnt_x_outer:
    cmp byte [rcx], 0
    je .wcnt_x_no
    xor r8d, r8d
.wcnt_x_inner:
    movzx r9d, byte [rdx + r8]
    test r9d, r9d
    jz .wcnt_x_yes
    movzx r10d, byte [rcx + r8]
    test r10d, r10d
    jz .wcnt_x_no
    lea r11d, [r9d - 'A']
    cmp r11d, 25
    ja .wcnt_x_c1
    add r9d, 32
.wcnt_x_c1:
    lea r11d, [r10d - 'A']
    cmp r11d, 25
    ja .wcnt_x_c2
    add r10d, 32
.wcnt_x_c2:
    cmp r9d, r10d
    jne .wcnt_x_next
    inc r8
    jmp .wcnt_x_inner
.wcnt_x_next:
    inc rcx
    jmp .wcnt_x_outer
.wcnt_x_yes:
    mov eax, 1
    ret
.wcnt_x_no:
    xor eax, eax
    ret

// _sf_w_copy_z(rcx=dst, rdx=src, r8=cap) -> rax=len
align 16
_sf_w_copy_z:
    test rcx, rcx
    jz .wcp_x_zero
    test r8, r8
    jz .wcp_x_zero
    test rdx, rdx
    jz .wcp_x_empty
    lea r9, [r8 - 1]
    xor eax, eax
.wcp_x_lp:
    cmp rax, r9
    jae .wcp_x_done
    movzx r10d, byte [rdx + rax]
    test r10d, r10d
    jz .wcp_x_done
    mov [rcx + rax], r10b
    inc rax
    jmp .wcp_x_lp
.wcp_x_done:
    mov byte [rcx + rax], 0
    ret
.wcp_x_empty:
    mov byte [rcx], 0
.wcp_x_zero:
    xor eax, eax
    ret

// _sf_w_is_font_ext(rcx=name) -> rax=1/0
align 16
_sf_w_is_font_ext:
    test rcx, rcx
    jz .wext_x_no
    xor r8d, r8d
.wext_x_len:
    cmp byte [rcx + r8], 0
    je .wext_x_chk
    inc r8
    jmp .wext_x_len
.wext_x_chk:
    cmp r8, 4
    jb .wext_x_no
    lea r9, [rcx + r8 - 4]
    cmp byte [r9], '.'
    jne .wext_x_no
    movzx eax, byte [r9 + 1]
    or eax, 32
    movzx r10d, byte [r9 + 2]
    or r10d, 32
    movzx r11d, byte [r9 + 3]
    or r11d, 32
    cmp r10d, 't'
    jne .wext_x_no
    cmp eax, 't'
    je .wext_x_t
    cmp eax, 'o'
    jne .wext_x_no
    cmp r11d, 'f'
    je .wext_x_yes
    jmp .wext_x_no
.wext_x_t:
    cmp r11d, 'f'
    je .wext_x_yes
    cmp r11d, 'c'
    je .wext_x_yes
.wext_x_no:
    xor eax, eax
    ret
.wext_x_yes:
    mov eax, 1
    ret

// _sf_w_utf16be_to_utf8(rcx=src, rdx=src_bytes, r8=dst, r9=dst_cap) -> rax=written
align 16
_sf_w_utf16be_to_utf8:
    test rcx, rcx
    jz .wu16_x_zero
    test rdx, rdx
    jz .wu16_x_zero
    test r8, r8
    jz .wu16_x_zero
    test r9, r9
    jz .wu16_x_zero
    frame save rbx, rsi, rdi, r12, r13, align 16
        mov rsi, rcx                    // src
        mov rbx, rdx                    // rem
        mov rdi, r8                     // dst
        mov r12, r9                     // cap
        xor r13d, r13d                  // written

        // Strip single leading BE BOM (0xFE 0xFF)
        cmp rbx, 2
        jb .wu16_x_lp
        movzx eax, byte [rsi]
        shl eax, 8
        movzx ecx, byte [rsi + 1]
        or eax, ecx
        cmp eax, 0xFEFF
        jne .wu16_x_lp
        add rsi, 2
        sub rbx, 2

    .wu16_x_lp:
        test rbx, rbx
        jz .wu16_x_done
        cmp rbx, 1
        je .wu16_x_odd
        movzx eax, byte [rsi]
        shl eax, 8
        movzx ecx, byte [rsi + 1]
        or eax, ecx
        add rsi, 2
        sub rbx, 2

        mov ecx, eax
        shr ecx, 11
        cmp ecx, 0x1B
        jne .wu16_x_enc
        mov ecx, eax
        shr ecx, 10
        cmp ecx, 0x36
        jne .wu16_x_fffd
        cmp rbx, 2
        jb .wu16_x_fffd
        movzx edx, byte [rsi]
        shl edx, 8
        movzx ecx, byte [rsi + 1]
        or edx, ecx
        mov ecx, edx
        shr ecx, 10
        cmp ecx, 0x37
        jne .wu16_x_fffd
        add rsi, 2
        sub rbx, 2
        and eax, 0x3FF
        and edx, 0x3FF
        shl eax, 10
        or eax, edx
        add eax, 0x10000
        jmp .wu16_x_enc
    .wu16_x_odd:
        xor ebx, ebx
    .wu16_x_fffd:
        mov eax, 0xFFFD
    .wu16_x_enc:
        mov rcx, r12
        sub rcx, r13
        cmp eax, 0x80
        jae .wu16_x_2b
        cmp rcx, 1
        jb .wu16_x_done
        mov [rdi + r13], al
        inc r13
        jmp .wu16_x_lp
    .wu16_x_2b:
        cmp eax, 0x800
        jae .wu16_x_3b
        cmp rcx, 2
        jb .wu16_x_done
        mov edx, eax
        shr edx, 6
        or edx, 0xC0
        mov [rdi + r13], dl
        inc r13
        mov edx, eax
        and edx, 0x3F
        or edx, 0x80
        mov [rdi + r13], dl
        inc r13
        jmp .wu16_x_lp
    .wu16_x_3b:
        cmp eax, 0x10000
        jae .wu16_x_4b
        cmp rcx, 3
        jb .wu16_x_done
        mov edx, eax
        shr edx, 12
        or edx, 0xE0
        mov [rdi + r13], dl
        inc r13
        mov edx, eax
        shr edx, 6
        and edx, 0x3F
        or edx, 0x80
        mov [rdi + r13], dl
        inc r13
        mov edx, eax
        and edx, 0x3F
        or edx, 0x80
        mov [rdi + r13], dl
        inc r13
        jmp .wu16_x_lp
    .wu16_x_4b:
        cmp rcx, 4
        jb .wu16_x_done
        mov edx, eax
        shr edx, 18
        or edx, 0xF0
        mov [rdi + r13], dl
        inc r13
        mov edx, eax
        shr edx, 12
        and edx, 0x3F
        or edx, 0x80
        mov [rdi + r13], dl
        inc r13
        mov edx, eax
        shr edx, 6
        and edx, 0x3F
        or edx, 0x80
        mov [rdi + r13], dl
        inc r13
        mov edx, eax
        and edx, 0x3F
        or edx, 0x80
        mov [rdi + r13], dl
        inc r13
        jmp .wu16_x_lp
    .wu16_x_done:
        mov rax, r13
    end
    ret
.wu16_x_zero:
    xor eax, eax
    ret

// _sf_w_parse_post(rcx=buf, rdx=len, r8=out_meta)
align 16
_sf_w_parse_post:
    cmp rdx, 16
    jb .wpp_x_ret
    mov eax, [rcx + 12]
    mov r9d, [r8 + SysfontMeta.flags]
    or r9d, SYSFONT_FLAG_MONO_KNOWN
    test eax, eax
    jz .wpp_x_st
    or r9d, SYSFONT_FLAG_MONO
.wpp_x_st:
    mov [r8 + SysfontMeta.flags], r9d
.wpp_x_ret:
    ret

// _sf_w_parse_os2(rcx=buf, rdx=len, r8=out_meta)
align 16
_sf_w_parse_os2:
    cmp rdx, 64
    jb .wpo_x_ret
    mov r9d, [r8 + SysfontMeta.flags]
    movzx eax, byte [rcx + 4]
    shl eax, 8
    movzx r10d, byte [rcx + 5]
    or eax, r10d
    cmp eax, 600
    jb .wpo_x_pan
    or r9d, SYSFONT_FLAG_BOLD
.wpo_x_pan:
    movzx eax, byte [rcx + 35]
    cmp eax, 9
    jne .wpo_x_pan_prop
    or r9d, SYSFONT_FLAG_MONO | SYSFONT_FLAG_MONO_KNOWN
    jmp .wpo_x_sel
.wpo_x_pan_prop:
    cmp eax, 2
    jb .wpo_x_sel
    cmp eax, 8
    ja .wpo_x_sel
    or r9d, SYSFONT_FLAG_MONO_KNOWN
.wpo_x_sel:
    movzx eax, byte [rcx + 62]
    shl eax, 8
    movzx r10d, byte [rcx + 63]
    or eax, r10d
    test eax, 1
    jz .wpo_x_sel_b
    or r9d, SYSFONT_FLAG_ITALIC
.wpo_x_sel_b:
    test eax, 32
    jz .wpo_x_st
    or r9d, SYSFONT_FLAG_BOLD
.wpo_x_st:
    mov [r8 + SysfontMeta.flags], r9d
.wpo_x_ret:
    ret

// _sf_w_parse_name(rcx=buf, rdx=len, r8=out_meta)
align 16
_sf_w_parse_name:
    cmp rdx, 6
    jb .wpn_x_early
    frame save rbx, rsi, rdi, r12, r13, r14, r15, outargs 32, locals(fp: u64, fo: u64, fl: u64, fu: u64, sp_: u64, so: u64, sl: u64, su: u64), align 16
        mov r12, rcx                    // buf
        mov r13, rdx                    // len
        mov r14, r8                     // meta
        mov qword [rsp + frame.fp], 0
        mov qword [rsp + frame.fo], 0
        mov qword [rsp + frame.fl], 0
        mov qword [rsp + frame.fu], 0
        mov qword [rsp + frame.sp_], 0
        mov qword [rsp + frame.so], 0
        mov qword [rsp + frame.sl], 0
        mov qword [rsp + frame.su], 0

        movzx ebx, byte [r12 + 2]
        shl ebx, 8
        movzx eax, byte [r12 + 3]
        or ebx, eax                     // count
        movzx esi, byte [r12 + 4]
        shl esi, 8
        movzx eax, byte [r12 + 5]
        or esi, eax                     // stringOffset

        cmp rsi, r13
        ja .wpn_x_done
        lea rax, [rbx + rbx * 2]
        shl rax, 2
        add rax, 6
        cmp rax, r13
        ja .wpn_x_done

        xor r15d, r15d
    .wpn_x_lp:
        cmp r15, rbx
        jae .wpn_x_decode
        lea rdi, [r15 + r15 * 2]
        shl rdi, 2
        lea rdi, [r12 + rdi + 6]        // rec

        movzx r8d, byte [rdi + 8]
        shl r8d, 8
        movzx eax, byte [rdi + 9]
        or r8d, eax                     // slen
        test r8, r8
        jz .wpn_x_next
        movzx r9d, byte [rdi + 10]
        shl r9d, 8
        movzx eax, byte [rdi + 11]
        or r9d, eax                     // soff
        add r9, rsi                     // abs_off
        lea rax, [r9 + r8]
        cmp rax, r13
        ja .wpn_x_next

        movzx eax, byte [rdi + 0]
        shl eax, 8
        movzx ecx, byte [rdi + 1]
        or eax, ecx                     // plat
        movzx ecx, byte [rdi + 2]
        shl ecx, 8
        movzx edx, byte [rdi + 3]
        or ecx, edx                     // enc
        movzx edx, byte [rdi + 4]
        shl edx, 8
        movzx r10d, byte [rdi + 5]
        or edx, r10d                    // lang

        xor r10d, r10d                  // bonus
        xor r11d, r11d                  // is_u16
        cmp eax, 3
        jne .wpn_x_p0
        cmp ecx, 1
        je .wpn_x_p3ok
        cmp ecx, 10
        jne .wpn_x_next
    .wpn_x_p3ok:
        mov r11d, 1
        mov r10d, 20
        cmp edx, 0x0409
        jne .wpn_x_nid
        mov r10d, 30
        jmp .wpn_x_nid
    .wpn_x_p0:
        test eax, eax
        jnz .wpn_x_p1
        mov r11d, 1
        mov r10d, 15
        jmp .wpn_x_nid
    .wpn_x_p1:
        cmp eax, 1
        jne .wpn_x_next
        test ecx, ecx
        jnz .wpn_x_next
        mov r10d, 5
        test edx, edx
        jnz .wpn_x_nid
        mov r10d, 10
    .wpn_x_nid:
        movzx eax, byte [rdi + 6]
        shl eax, 8
        movzx ecx, byte [rdi + 7]
        or eax, ecx                     // nid
        cmp eax, 16
        je .wpn_x_f16
        cmp eax, 1
        je .wpn_x_f1
        cmp eax, 17
        je .wpn_x_s17
        cmp eax, 2
        je .wpn_x_s2
        jmp .wpn_x_next
    .wpn_x_f16:
        add r10, 100
        jmp .wpn_x_uf
    .wpn_x_f1:
        add r10, 50
    .wpn_x_uf:
        cmp r10, [rsp + frame.fp]
        jbe .wpn_x_next
        mov [rsp + frame.fp], r10
        mov [rsp + frame.fo], r9
        mov [rsp + frame.fl], r8
        mov [rsp + frame.fu], r11
        jmp .wpn_x_next
    .wpn_x_s17:
        add r10, 100
        jmp .wpn_x_us
    .wpn_x_s2:
        add r10, 50
    .wpn_x_us:
        cmp r10, [rsp + frame.sp_]
        jbe .wpn_x_next
        mov [rsp + frame.sp_], r10
        mov [rsp + frame.so], r9
        mov [rsp + frame.sl], r8
        mov [rsp + frame.su], r11
    .wpn_x_next:
        inc r15
        jmp .wpn_x_lp

    .wpn_x_decode:
        cmp qword [rsp + frame.fp], 0
        je .wpn_x_dsub
        mov rcx, [rsp + frame.fo]
        add rcx, r12
        mov rdx, [rsp + frame.fl]
        cmp qword [rsp + frame.fu], 0
        je .wpn_x_fmac
        mov r8, r14
        mov r9d, 127
        call _sf_w_utf16be_to_utf8
        mov byte [r14 + rax], 0
        jmp .wpn_x_dsub
    .wpn_x_fmac:
        cmp rdx, 127
        jbe .wpn_x_fm0
        mov edx, 127
    .wpn_x_fm0:
        xor eax, eax
    .wpn_x_fmlp:
        cmp rax, rdx
        jae .wpn_x_fmd
        movzx r8d, byte [rcx + rax]
        cmp r8d, 128
        jb .wpn_x_fms
        mov r8d, '?'
    .wpn_x_fms:
        mov [r14 + rax], r8b
        inc rax
        jmp .wpn_x_fmlp
    .wpn_x_fmd:
        mov byte [r14 + rdx], 0

    .wpn_x_dsub:
        cmp qword [rsp + frame.sp_], 0
        je .wpn_x_done
        mov rcx, [rsp + frame.so]
        add rcx, r12
        mov rdx, [rsp + frame.sl]
        lea r8, [r14 + SysfontMeta.subfamily]
        cmp qword [rsp + frame.su], 0
        je .wpn_x_smac
        mov r9d, 63
        call _sf_w_utf16be_to_utf8
        mov byte [r14 + SysfontMeta.subfamily + rax], 0
        jmp .wpn_x_sflg
    .wpn_x_smac:
        cmp rdx, 63
        jbe .wpn_x_sm0
        mov edx, 63
    .wpn_x_sm0:
        xor eax, eax
    .wpn_x_smlp:
        cmp rax, rdx
        jae .wpn_x_smd
        movzx r9d, byte [rcx + rax]
        cmp r9d, 128
        jb .wpn_x_sms
        mov r9d, '?'
    .wpn_x_sms:
        mov [r8 + rax], r9b
        inc rax
        jmp .wpn_x_smlp
    .wpn_x_smd:
        mov byte [r8 + rdx], 0
    .wpn_x_sflg:
        lea rcx, [r14 + SysfontMeta.subfamily]
        lea rdx, [rip + _sf_w_tok_bold]
        call _sf_w_contains_ci
        test rax, rax
        jz .wpn_x_sit
        or dword [r14 + SysfontMeta.flags], SYSFONT_FLAG_BOLD
    .wpn_x_sit:
        lea rcx, [r14 + SysfontMeta.subfamily]
        lea rdx, [rip + _sf_w_tok_italic]
        call _sf_w_contains_ci
        test rax, rax
        jnz .wpn_x_setit
        lea rcx, [r14 + SysfontMeta.subfamily]
        lea rdx, [rip + _sf_w_tok_oblique]
        call _sf_w_contains_ci
        test rax, rax
        jz .wpn_x_done
    .wpn_x_setit:
        or dword [r14 + SysfontMeta.flags], SYSFONT_FLAG_ITALIC
    .wpn_x_done:
    end
.wpn_x_early:
    ret

// sysfont_parse_sfnt(rcx=buf, rdx=buf_len, r8=out_meta) -> rax=1/0
align 16
sysfont_parse_sfnt:
    test rcx, rcx
    jz .wpsf_x_zero
    test r8, r8
    jz .wpsf_x_zero
    mov byte [r8 + SysfontMeta.family], 0
    mov byte [r8 + SysfontMeta.subfamily], 0
    mov dword [r8 + SysfontMeta.flags], 0
    mov dword [r8 + SysfontMeta.ttc_count], 0
    cmp rdx, 12
    jb .wpsf_x_zero

    frame save rbx, rsi, rdi, r12, r13, r14, r15, outargs 32, locals(noff: u64, nlen: u64, ttc_c: u64), align 16
        mov r12, rcx                    // buf
        mov r13, rdx                    // blen
        mov r14, r8                     // meta
        mov qword [rsp + frame.noff], 0
        mov qword [rsp + frame.nlen], 0
        mov qword [rsp + frame.ttc_c], 1
        xor ebx, ebx                    // sfnt_base

        mov eax, [r12]
        bswap eax
        cmp eax, 0x74746366             // 'ttcf'
        jne .wpsf_x_ver
        cmp r13, 16
        jb .wpsf_x_fail
        mov eax, [r12 + 8]
        bswap eax
        test eax, eax
        jz .wpsf_x_fail
        mov [rsp + frame.ttc_c], rax
        mov ebx, [r12 + 12]
        bswap ebx
        lea rax, [rbx + 12]
        cmp rax, r13
        ja .wpsf_x_fail
        mov eax, [r12 + rbx]
        bswap eax

    .wpsf_x_ver:
        cmp eax, 0x00010000
        je .wpsf_x_vok
        cmp eax, 0x4F54544F
        je .wpsf_x_vok
        cmp eax, 0x74727565
        jne .wpsf_x_fail
    .wpsf_x_vok:
        movzx esi, byte [r12 + rbx + 4]
        shl esi, 8
        movzx eax, byte [r12 + rbx + 5]
        or esi, eax                     // ntbl
        mov rax, rsi
        shl rax, 4
        add rax, rbx
        add rax, 12
        cmp rax, r13
        ja .wpsf_x_fail
        mov rax, [rsp + frame.ttc_c]
        mov [r14 + SysfontMeta.ttc_count], eax

        xor r15d, r15d
    .wpsf_x_lp:
        cmp r15, rsi
        jae .wpsf_x_name
        mov rdi, r15
        shl rdi, 4
        add rdi, rbx
        lea rdi, [r12 + rdi + 12]       // rec
        mov r8d, [rdi + 8]
        bswap r8d                       // toff
        mov r9d, [rdi + 12]
        bswap r9d                       // tlen
        lea rax, [r8 + r9]
        cmp rax, r13
        ja .wpsf_x_next
        mov eax, [rdi]
        bswap eax
        cmp eax, 0x706F7374             // 'post'
        jne .wpsf_x_os2
        lea rcx, [r12 + r8]
        mov rdx, r9
        mov r8, r14
        call _sf_w_parse_post
        jmp .wpsf_x_next
    .wpsf_x_os2:
        cmp eax, 0x4F532F32             // 'OS/2'
        jne .wpsf_x_tn
        lea rcx, [r12 + r8]
        mov rdx, r9
        mov r8, r14
        call _sf_w_parse_os2
        jmp .wpsf_x_next
    .wpsf_x_tn:
        cmp eax, 0x6E616D65             // 'name'
        jne .wpsf_x_next
        mov [rsp + frame.noff], r8
        mov [rsp + frame.nlen], r9
    .wpsf_x_next:
        inc r15
        jmp .wpsf_x_lp

    .wpsf_x_name:
        mov rdx, [rsp + frame.nlen]
        cmp rdx, 6
        jb .wpsf_x_ok
        mov rcx, [rsp + frame.noff]
        add rcx, r12
        mov r8, r14
        call _sf_w_parse_name
    .wpsf_x_ok:
        mov eax, 1
        jmp .wpsf_x_ret
    .wpsf_x_fail:
        xor eax, eax
    .wpsf_x_ret:
    end
    ret
.wpsf_x_zero:
    xor eax, eax
    ret

// _sf_w_read_file_meta(rcx=path, rdx=out_meta) -> rax=1/0
align 16
_sf_w_read_file_meta:
    test rcx, rcx
    jz .wrfm_x_zero
    test rdx, rdx
    jz .wrfm_x_zero
    mov byte [rdx + SysfontMeta.family], 0
    mov byte [rdx + SysfontMeta.subfamily], 0
    mov dword [rdx + SysfontMeta.flags], 0
    mov dword [rdx + SysfontMeta.ttc_count], 0

    frame save rbx, rsi, rdi, r12, r13, r14, r15, outargs 32, locals(buf: u8[3072], po: u64, pl: u64, oo: u64, ol: u64, no: u64, nl: u64, ttc_c: u64), align 16
        mov r12, rdx                    // meta
        mov qword [rsp + frame.po], 0
        mov qword [rsp + frame.pl], 0
        mov qword [rsp + frame.oo], 0
        mov qword [rsp + frame.ol], 0
        mov qword [rsp + frame.no], 0
        mov qword [rsp + frame.nl], 0
        mov qword [rsp + frame.ttc_c], 1

        mov edx, w32.GENERIC_READ
        mov r8d, w32.OPEN_EXISTING
        mov r9d, w32.FILE_ATTRIBUTE_NORMAL
        call wfs.fs_open
        cmp rax, -1
        je .wrfm_x_fail_noh
        mov r13, rax                    // handle

        mov rcx, r13
        call wfs.fs_file_size
        cmp rax, 12
        jl .wrfm_x_cfail
        mov r14, rax                    // fsz

        mov rcx, r13
        lea rdx, [rsp + frame.buf]
        mov r8d, 2048
        cmp r14, r8
        cmovb r8, r14
        xor r9d, r9d
        call wfs.fs_pread
        cmp rax, 12
        jl .wrfm_x_cfail
        mov r15, rax                    // nread
        xor ebx, ebx                    // sfnt_rel

        mov eax, [rsp + frame.buf]
        bswap eax
        cmp eax, 0x74746366
        jne .wrfm_x_ver
        cmp r15, 16
        jb .wrfm_x_cfail
        mov eax, [rsp + frame.buf + 8]
        bswap eax
        test eax, eax
        jz .wrfm_x_cfail
        mov [rsp + frame.ttc_c], rax
        mov ebx, [rsp + frame.buf + 12]
        bswap ebx
        lea rax, [rbx + 12]
        cmp rax, r14
        ja .wrfm_x_cfail
        cmp rax, r15
        jbe .wrfm_x_ttc_in
        mov rcx, r13
        lea rdx, [rsp + frame.buf]
        mov r8d, 2048
        mov r9, rbx
        call wfs.fs_pread
        cmp rax, 12
        jl .wrfm_x_cfail
        mov r15, rax
        xor ebx, ebx
    .wrfm_x_ttc_in:
        mov eax, [rsp + frame.buf + rbx]
        bswap eax
    .wrfm_x_ver:
        cmp eax, 0x00010000
        je .wrfm_x_vok
        cmp eax, 0x4F54544F
        je .wrfm_x_vok
        cmp eax, 0x74727565
        jne .wrfm_x_cfail
    .wrfm_x_vok:
        movzx esi, byte [rsp + frame.buf + rbx + 4]
        shl esi, 8
        movzx eax, byte [rsp + frame.buf + rbx + 5]
        or esi, eax                     // ntbl
        mov rax, r15
        sub rax, rbx
        sub rax, 12
        shr rax, 4
        cmp rsi, rax
        cmova rsi, rax
        mov rax, [rsp + frame.ttc_c]
        mov [r12 + SysfontMeta.ttc_count], eax

        lea rdi, [rsp + frame.buf + rbx + 12]
        xor ecx, ecx
    .wrfm_x_dir:
        cmp rcx, rsi
        jae .wrfm_x_tbls
        mov r8d, [rdi + 8]
        bswap r8d
        mov r9d, [rdi + 12]
        bswap r9d
        lea rax, [r8 + r9]
        cmp rax, r14
        ja .wrfm_x_dn
        mov eax, [rdi]
        bswap eax
        cmp eax, 0x706F7374
        jne .wrfm_x_do
        mov [rsp + frame.po], r8
        mov [rsp + frame.pl], r9
        jmp .wrfm_x_dn
    .wrfm_x_do:
        cmp eax, 0x4F532F32
        jne .wrfm_x_dnm
        mov [rsp + frame.oo], r8
        mov [rsp + frame.ol], r9
        jmp .wrfm_x_dn
    .wrfm_x_dnm:
        cmp eax, 0x6E616D65
        jne .wrfm_x_dn
        mov [rsp + frame.no], r8
        mov [rsp + frame.nl], r9
    .wrfm_x_dn:
        add rdi, 16
        inc rcx
        jmp .wrfm_x_dir

    .wrfm_x_tbls:
        cmp qword [rsp + frame.pl], 16
        jb .wrfm_x_os2
        mov rcx, r13
        lea rdx, [rsp + frame.buf]
        mov r8d, 16
        mov r9, [rsp + frame.po]
        call wfs.fs_pread
        cmp rax, 16
        jl .wrfm_x_os2
        lea rcx, [rsp + frame.buf]
        mov rdx, rax
        mov r8, r12
        call _sf_w_parse_post
    .wrfm_x_os2:
        cmp qword [rsp + frame.ol], 64
        jb .wrfm_x_nm
        mov rcx, r13
        lea rdx, [rsp + frame.buf]
        mov r8d, 64
        mov r9, [rsp + frame.oo]
        call wfs.fs_pread
        cmp rax, 64
        jl .wrfm_x_nm
        lea rcx, [rsp + frame.buf]
        mov rdx, rax
        mov r8, r12
        call _sf_w_parse_os2
    .wrfm_x_nm:
        mov r8, [rsp + frame.nl]
        cmp r8, 6
        jb .wrfm_x_ok
        mov eax, 3072
        cmp r8, rax
        cmova r8, rax
        mov rcx, r13
        lea rdx, [rsp + frame.buf]
        mov r9, [rsp + frame.no]
        call wfs.fs_pread
        cmp rax, 6
        jl .wrfm_x_ok
        lea rcx, [rsp + frame.buf]
        mov rdx, rax
        mov r8, r12
        call _sf_w_parse_name
    .wrfm_x_ok:
        mov rcx, r13
        call wfs.fs_close
        mov eax, 1
        jmp .wrfm_x_ret
    .wrfm_x_cfail:
        mov rcx, r13
        call wfs.fs_close
    .wrfm_x_fail_noh:
        xor eax, eax
    .wrfm_x_ret:
    end
    ret
.wrfm_x_zero:
    xor eax, eax
    ret

// _sf_w_scan_dir_enum(rcx=dir_path, rdx=filter_flags, r8=out_entries, r9=state_ptr[cnt, max])
align 16
_sf_w_scan_dir_enum:
    frame save rbx, rsi, rdi, r12, r13, r14, r15, outargs 32, locals(fdata: w32.Win32FindDataA, meta: SysfontMeta, path_buf: u8[304], hfind: u64, dlen: u64, is_mono: u64, is_bold: u64), align 16
        mov r12, rcx                    // dir_path
        mov r13, rdx                    // filter_flags
        mov r14, r8                     // entries
        mov r15, r9                     // state_ptr

        lea rcx, [rsp + frame.path_buf]
        mov rdx, r12
        mov r8d, 290
        call _sf_w_copy_z
        test rax, rax
        jz .wsde_x_ret
        mov [rsp + frame.dlen], rax
        mov byte [rsp + frame.path_buf + rax], '\\'
        mov byte [rsp + frame.path_buf + rax + 1], '*'
        mov byte [rsp + frame.path_buf + rax + 2], 0

        lea rcx, [rsp + frame.path_buf]
        lea rdx, [rsp + frame.fdata]
        call wfs.fs_find_first
        cmp rax, -1
        je .wsde_x_ret
        mov [rsp + frame.hfind], rax

    .wsde_x_lp:
        test dword [rsp + frame.fdata + w32.Win32FindDataA.file_attributes], w32.FILE_ATTRIBUTE_DIRECTORY
        jnz .wsde_x_next

        lea rcx, [rsp + frame.fdata + w32.Win32FindDataA.file_name]
        call _sf_w_is_font_ext
        test rax, rax
        jz .wsde_x_next

        mov rbx, [rsp + frame.dlen]
        mov byte [rsp + frame.path_buf + rbx], '\\'
        inc rbx
        cmp rbx, 255
        jae .wsde_x_next
        lea rcx, [rsp + frame.path_buf + rbx]
        lea rdx, [rsp + frame.fdata + w32.Win32FindDataA.file_name]
        mov r8d, 256
        sub r8, rbx
        call _sf_w_copy_z
        add rax, rbx
        cmp rax, 255
        jae .wsde_x_next

        lea rcx, [rsp + frame.path_buf]
        lea rdx, [rsp + frame.meta]
        call _sf_w_read_file_meta
        test rax, rax
        jz .wsde_x_next

        cmp byte [rsp + frame.meta + SysfontMeta.family], 0
        jne .wsde_x_mono
        lea rcx, [rsp + frame.meta + SysfontMeta.family]
        lea rdx, [rsp + frame.fdata + w32.Win32FindDataA.file_name]
        mov r8d, 128
        call _sf_w_copy_z
        xor ecx, ecx
    .wsde_x_stem:
        movzx eax, byte [rsp + frame.meta + SysfontMeta.family + rcx]
        test eax, eax
        jz .wsde_x_mono
        cmp eax, '.'
        je .wsde_x_cut
        cmp eax, '-'
        je .wsde_x_cut
        inc rcx
        jmp .wsde_x_stem
    .wsde_x_cut:
        test rcx, rcx
        jz .wsde_x_mono
        mov byte [rsp + frame.meta + SysfontMeta.family + rcx], 0

    .wsde_x_mono:
        mov eax, [rsp + frame.meta + SysfontMeta.flags]
        test eax, SYSFONT_FLAG_MONO_KNOWN
        jz .wsde_x_mheur
        test eax, SYSFONT_FLAG_MONO
        setnz al
        movzx eax, al
        mov [rsp + frame.is_mono], rax
        jmp .wsde_x_flt
    .wsde_x_mheur:
        lea rcx, [rsp + frame.meta + SysfontMeta.family]
        lea rdx, [rip + _sf_w_tok_mono]
        call _sf_w_contains_ci
        mov [rsp + frame.is_mono], rax

    .wsde_x_flt:
        mov rax, [rsp + frame.is_mono]
        cmp r13, SYSFONT_FILTER_MONO
        jne .wsde_x_fltp
        test rax, rax
        jz .wsde_x_next
        jmp .wsde_x_bold
    .wsde_x_fltp:
        cmp r13, SYSFONT_FILTER_PROP
        jne .wsde_x_bold
        test rax, rax
        jnz .wsde_x_next

    .wsde_x_bold:
        test dword [rsp + frame.meta + SysfontMeta.flags], SYSFONT_FLAG_BOLD
        jnz .wsde_x_isb
        lea rcx, [rsp + frame.fdata + w32.Win32FindDataA.file_name]
        lea rdx, [rip + _sf_w_tok_bold]
        call _sf_w_contains_ci
        mov [rsp + frame.is_bold], rax
        jmp .wsde_x_dedup
    .wsde_x_isb:
        mov qword [rsp + frame.is_bold], 1

    .wsde_x_dedup:
        mov rsi, [r15]                  // cur_cnt
        xor edi, edi
    .wsde_x_flp:
        cmp rdi, rsi
        jae .wsde_x_app
        imul rcx, rdi, SysfontEntry.SIZE
        add rcx, r14
        lea rdx, [rsp + frame.meta + SysfontMeta.family]
        call _sf_w_eq_ci
        test rax, rax
        jnz .wsde_x_merge
        inc rdi
        jmp .wsde_x_flp

    .wsde_x_merge:
        imul rbx, rdi, SysfontEntry.SIZE
        add rbx, r14
        mov eax, [rbx + SysfontEntry.flags]
        cmp qword [rsp + frame.is_bold], 0
        jne .wsde_x_mb
        test eax, SYSFONT_FLAG_HAS_REG
        jnz .wsde_x_next
        or eax, SYSFONT_FLAG_HAS_REG
        mov [rbx + SysfontEntry.flags], eax
        lea rcx, [rbx + SysfontEntry.reg_path]
        lea rdx, [rsp + frame.path_buf]
        mov r8d, 256
        call _sf_w_copy_z
        jmp .wsde_x_next
    .wsde_x_mb:
        test eax, SYSFONT_FLAG_HAS_BOLD
        jnz .wsde_x_next
        or eax, SYSFONT_FLAG_HAS_BOLD
        mov [rbx + SysfontEntry.flags], eax
        lea rcx, [rbx + SysfontEntry.bold_path]
        lea rdx, [rsp + frame.path_buf]
        mov r8d, 256
        call _sf_w_copy_z
        jmp .wsde_x_next

    .wsde_x_app:
        cmp rsi, [r15 + 8]
        jae .wsde_x_next
        imul rbx, rsi, SysfontEntry.SIZE
        add rbx, r14
        mov byte [rbx + SysfontEntry.family], 0
        mov byte [rbx + SysfontEntry.reg_path], 0
        mov byte [rbx + SysfontEntry.bold_path], 0
        mov dword [rbx + SysfontEntry.ttc_index], 0

        mov eax, [rsp + frame.meta + SysfontMeta.flags]
        and eax, SYSFONT_FLAG_MONO | SYSFONT_FLAG_MONO_KNOWN
        cmp qword [rsp + frame.is_mono], 0
        je .wsde_x_ab
        or eax, SYSFONT_FLAG_MONO
    .wsde_x_ab:
        cmp qword [rsp + frame.is_bold], 0
        jne .wsde_x_aisb
        or eax, SYSFONT_FLAG_HAS_REG
        mov [rbx + SysfontEntry.flags], eax
        lea rcx, [rbx + SysfontEntry.reg_path]
        jmp .wsde_x_acp
    .wsde_x_aisb:
        or eax, SYSFONT_FLAG_HAS_BOLD
        mov [rbx + SysfontEntry.flags], eax
        lea rcx, [rbx + SysfontEntry.bold_path]
    .wsde_x_acp:
        lea rdx, [rsp + frame.path_buf]
        mov r8d, 256
        call _sf_w_copy_z
        mov rcx, rbx
        lea rdx, [rsp + frame.meta + SysfontMeta.family]
        mov r8d, 128
        call _sf_w_copy_z
        inc rsi
        mov [r15], rsi

    .wsde_x_next:
        mov rcx, [rsp + frame.hfind]
        lea rdx, [rsp + frame.fdata]
        call wfs.fs_find_next
        test rax, rax
        jnz .wsde_x_lp

        mov rcx, [rsp + frame.hfind]
        call wfs.fs_find_close
    .wsde_x_ret:
    end
    ret

// sysfont_enumerate(rcx=filter_flags, rdx=envp_ignored, r8=out_entries, r9=max_entries) -> rax=count
align 16
sysfont_enumerate:
    test r8, r8
    jz .wse_x_zero
    test r9, r9
    jz .wse_x_zero
    frame save rbx, r12, outargs 32, locals(dir_buf: u8[320], state: u64[2]), align 16
        mov rbx, rcx                    // filter_flags
        mov r12, r8                     // out_entries
        mov qword [rsp + frame.state], 0
        mov [rsp + frame.state + 8], r9

        // 1. %LOCALAPPDATA%\Microsoft\Windows\Fonts
        lea rcx, [rip + _sf_w_env_localappdata]
        lea rdx, [rsp + frame.dir_buf]
        mov r8d, 260
        call wproc.env_get
        test eax, eax
        jz .wse_x_sys
        cmp eax, 260
        jae .wse_x_sys
        mov eax, eax
        lea rcx, [rsp + frame.dir_buf + rax]
        lea rdx, [rip + _sf_w_sub_ms_fonts]
        mov r8d, 60
        call _sf_w_copy_z

        lea rcx, [rsp + frame.dir_buf]
        mov rdx, rbx
        mov r8, r12
        lea r9, [rsp + frame.state]
        call _sf_w_scan_dir_enum

    .wse_x_sys:
        // 2. C:\Windows\Fonts
        lea rcx, [rip + _sf_w_sys_fonts]
        mov rdx, rbx
        mov r8, r12
        lea r9, [rsp + frame.state]
        call _sf_w_scan_dir_enum

        mov rax, [rsp + frame.state]
    end
    ret
.wse_x_zero:
    xor eax, eax
    ret

// _sf_w_scan_dir_resolve(rcx=dir_path, rdx=fam_cstr, r8=out_reg, r9=ctx[out_bold, cap]) -> rax=1/0
align 16
_sf_w_scan_dir_resolve:
    frame save rbx, rsi, rdi, r12, r13, r14, r15, outargs 32, locals(fdata: w32.Win32FindDataA, path_buf: u8[304], hfind: u64, dlen: u64), align 16
        mov r12, rcx                    // dir_path
        mov r13, rdx                    // fam_cstr
        mov r14, r8                     // out_reg
        mov r15, r9                     // ctx
        xor esi, esi                    // found_reg
        xor edi, edi                    // found_bold

        lea rcx, [rsp + frame.path_buf]
        mov rdx, r12
        mov r8d, 290
        call _sf_w_copy_z
        test rax, rax
        jz .wsdr_x_ret
        mov [rsp + frame.dlen], rax
        mov byte [rsp + frame.path_buf + rax], '\\'
        mov byte [rsp + frame.path_buf + rax + 1], '*'
        mov byte [rsp + frame.path_buf + rax + 2], 0

        lea rcx, [rsp + frame.path_buf]
        lea rdx, [rsp + frame.fdata]
        call wfs.fs_find_first
        cmp rax, -1
        je .wsdr_x_ret
        mov [rsp + frame.hfind], rax

    .wsdr_x_lp:
        test dword [rsp + frame.fdata + w32.Win32FindDataA.file_attributes], w32.FILE_ATTRIBUTE_DIRECTORY
        jnz .wsdr_x_next
        lea rcx, [rsp + frame.fdata + w32.Win32FindDataA.file_name]
        call _sf_w_is_font_ext
        test rax, rax
        jz .wsdr_x_next

        lea rcx, [rsp + frame.fdata + w32.Win32FindDataA.file_name]
        mov rdx, r13
        call _sf_w_contains_ci
        test rax, rax
        jz .wsdr_x_next

        mov rbx, [rsp + frame.dlen]
        mov byte [rsp + frame.path_buf + rbx], '\\'
        inc rbx
        cmp rbx, [r15 + 8]
        jae .wsdr_x_next
        lea rcx, [rsp + frame.path_buf + rbx]
        lea rdx, [rsp + frame.fdata + w32.Win32FindDataA.file_name]
        mov r8d, 304
        sub r8, rbx
        call _sf_w_copy_z
        lea rax, [rax + rbx + 1]
        cmp rax, [r15 + 8]
        ja .wsdr_x_next

        lea rcx, [rsp + frame.fdata + w32.Win32FindDataA.file_name]
        lea rdx, [rip + _sf_w_tok_bold]
        call _sf_w_contains_ci
        test rax, rax
        jnz .wsdr_x_bold
        test esi, esi
        jnz .wsdr_x_next
        mov rcx, r14
        lea rdx, [rsp + frame.path_buf]
        mov r8, [r15 + 8]
        call _sf_w_copy_z
        mov esi, 1
        jmp .wsdr_x_next
    .wsdr_x_bold:
        test edi, edi
        jnz .wsdr_x_next
        mov rcx, [r15]
        test rcx, rcx
        jz .wsdr_x_next
        lea rdx, [rsp + frame.path_buf]
        mov r8, [r15 + 8]
        call _sf_w_copy_z
        mov edi, 1
    .wsdr_x_next:
        mov rcx, [rsp + frame.hfind]
        lea rdx, [rsp + frame.fdata]
        call wfs.fs_find_next
        test rax, rax
        jnz .wsdr_x_lp

        mov rcx, [rsp + frame.hfind]
        call wfs.fs_find_close
    .wsdr_x_ret:
        mov eax, esi
    end
    ret

// sysfont_resolve_win(rcx=query_cstr, rdx=out_reg_path, r8=out_bold_path, r9=cap) -> rax=1/0
align 16
sysfont_resolve_win:
    test rdx, rdx
    jz .wsrw_x_zero
    test r9, r9
    jz .wsrw_x_zero
    mov byte [rdx], 0
    test r8, r8
    jz .wsrw_x_enter
    mov byte [r8], 0
.wsrw_x_enter:
    frame save rbx, rsi, rdi, r12, r13, r14, outargs 32, locals(user_dir: u8[320], ctx: u64[2], has_udir: u64), align 16
        mov r12, rcx                    // query
        mov r13, rdx                    // out_reg
        mov r14, r8                     // out_bold
        mov [rsp + frame.ctx], r8
        mov [rsp + frame.ctx + 8], r9
        mov qword [rsp + frame.has_udir], 0

        test r12, r12
        jz .wsrw_x_def
        cmp byte [r12], 0
        jne .wsrw_x_env
    .wsrw_x_def:
        lea r12, [rip + _sf_w_q_mono]

    .wsrw_x_env:
        lea rcx, [rip + _sf_w_env_localappdata]
        lea rdx, [rsp + frame.user_dir]
        mov r8d, 260
        call wproc.env_get
        test eax, eax
        jz .wsrw_x_cls
        cmp eax, 260
        jae .wsrw_x_cls
        mov eax, eax
        lea rcx, [rsp + frame.user_dir + rax]
        lea rdx, [rip + _sf_w_sub_ms_fonts]
        mov r8d, 60
        call _sf_w_copy_z
        mov qword [rsp + frame.has_udir], 1

    .wsrw_x_cls:
        mov rcx, r12
        lea rdx, [rip + _sf_w_q_mono]
        call _sf_w_eq_ci
        test rax, rax
        jnz .wsrw_x_mono
        mov rcx, r12
        lea rdx, [rip + _sf_w_q_sans]
        call _sf_w_eq_ci
        test rax, rax
        jnz .wsrw_x_sans
        mov rcx, r12
        lea rdx, [rip + _sf_w_q_serif]
        call _sf_w_eq_ci
        test rax, rax
        jnz .wsrw_x_serif

        mov rsi, r12
        jmp .wsrw_x_one

    .wsrw_x_mono:
        xor ebx, ebx
    .wsrw_x_mlp:
        cmp rbx, 5
        jae .wsrw_x_fail
        test rbx, rbx
        jne .wsrw_x_m1
        lea rsi, [rip + _sf_w_fb_m0]
        jmp .wsrw_x_mgo
    .wsrw_x_m1:
        cmp rbx, 1
        jne .wsrw_x_m2
        lea rsi, [rip + _sf_w_fb_m1]
        jmp .wsrw_x_mgo
    .wsrw_x_m2:
        cmp rbx, 2
        jne .wsrw_x_m3
        lea rsi, [rip + _sf_w_fb_m2]
        jmp .wsrw_x_mgo
    .wsrw_x_m3:
        cmp rbx, 3
        jne .wsrw_x_m4
        lea rsi, [rip + _sf_w_fb_m3]
        jmp .wsrw_x_mgo
    .wsrw_x_m4:
        lea rsi, [rip + _sf_w_fb_m4]
    .wsrw_x_mgo:
        cmp qword [rsp + frame.has_udir], 0
        je .wsrw_x_msys
        lea rcx, [rsp + frame.user_dir]
        mov rdx, rsi
        mov r8, r13
        lea r9, [rsp + frame.ctx]
        call _sf_w_scan_dir_resolve
        test rax, rax
        jnz .wsrw_x_found
    .wsrw_x_msys:
        lea rcx, [rip + _sf_w_sys_fonts]
        mov rdx, rsi
        mov r8, r13
        lea r9, [rsp + frame.ctx]
        call _sf_w_scan_dir_resolve
        test rax, rax
        jnz .wsrw_x_found
        inc rbx
        jmp .wsrw_x_mlp

    .wsrw_x_sans:
        xor ebx, ebx
    .wsrw_x_slp:
        cmp rbx, 3
        jae .wsrw_x_fail
        test rbx, rbx
        jne .wsrw_x_s1
        lea rsi, [rip + _sf_w_fb_s0]
        jmp .wsrw_x_sgo
    .wsrw_x_s1:
        cmp rbx, 1
        jne .wsrw_x_s2
        lea rsi, [rip + _sf_w_fb_s1]
        jmp .wsrw_x_sgo
    .wsrw_x_s2:
        lea rsi, [rip + _sf_w_fb_s2]
    .wsrw_x_sgo:
        cmp qword [rsp + frame.has_udir], 0
        je .wsrw_x_ssys
        lea rcx, [rsp + frame.user_dir]
        mov rdx, rsi
        mov r8, r13
        lea r9, [rsp + frame.ctx]
        call _sf_w_scan_dir_resolve
        test rax, rax
        jnz .wsrw_x_found
    .wsrw_x_ssys:
        lea rcx, [rip + _sf_w_sys_fonts]
        mov rdx, rsi
        mov r8, r13
        lea r9, [rsp + frame.ctx]
        call _sf_w_scan_dir_resolve
        test rax, rax
        jnz .wsrw_x_found
        inc rbx
        jmp .wsrw_x_slp

    .wsrw_x_serif:
        xor ebx, ebx
    .wsrw_x_rlp:
        cmp rbx, 3
        jae .wsrw_x_fail
        test rbx, rbx
        jne .wsrw_x_r1
        lea rsi, [rip + _sf_w_fb_r0]
        jmp .wsrw_x_rgo
    .wsrw_x_r1:
        cmp rbx, 1
        jne .wsrw_x_r2
        lea rsi, [rip + _sf_w_fb_r1]
        jmp .wsrw_x_rgo
    .wsrw_x_r2:
        lea rsi, [rip + _sf_w_fb_r2]
    .wsrw_x_rgo:
        cmp qword [rsp + frame.has_udir], 0
        je .wsrw_x_rsys
        lea rcx, [rsp + frame.user_dir]
        mov rdx, rsi
        mov r8, r13
        lea r9, [rsp + frame.ctx]
        call _sf_w_scan_dir_resolve
        test rax, rax
        jnz .wsrw_x_found
    .wsrw_x_rsys:
        lea rcx, [rip + _sf_w_sys_fonts]
        mov rdx, rsi
        mov r8, r13
        lea r9, [rsp + frame.ctx]
        call _sf_w_scan_dir_resolve
        test rax, rax
        jnz .wsrw_x_found
        inc rbx
        jmp .wsrw_x_rlp

    .wsrw_x_one:
        cmp qword [rsp + frame.has_udir], 0
        je .wsrw_x_onesys
        lea rcx, [rsp + frame.user_dir]
        mov rdx, rsi
        mov r8, r13
        lea r9, [rsp + frame.ctx]
        call _sf_w_scan_dir_resolve
        test rax, rax
        jnz .wsrw_x_found
    .wsrw_x_onesys:
        lea rcx, [rip + _sf_w_sys_fonts]
        mov rdx, rsi
        mov r8, r13
        lea r9, [rsp + frame.ctx]
        call _sf_w_scan_dir_resolve
        test rax, rax
        jnz .wsrw_x_found
        jmp .wsrw_x_fail

    .wsrw_x_found:
        test r14, r14
        jz .wsrw_x_ok
        cmp byte [r14], 0
        jne .wsrw_x_ok
        mov rcx, r14
        mov rdx, r13
        mov r8, [rsp + frame.ctx + 8]
        call _sf_w_copy_z
    .wsrw_x_ok:
        mov eax, 1
        jmp .wsrw_x_ret
    .wsrw_x_fail:
        xor eax, eax
    .wsrw_x_ret:
    end
    ret
.wsrw_x_zero:
    xor eax, eax
    ret

end // end if_arch aarch64 / elseif_arch x86_64

// ---- Windows Immutable String Literals ----
_sf_w_env_localappdata: byte "LOCALAPPDATA", 0
_sf_w_sub_ms_fonts:     byte "\\Microsoft\\Windows\\Fonts", 0
_sf_w_sys_fonts:        byte "C:\\Windows\\Fonts", 0
_sf_w_q_mono:           byte "monospace", 0
_sf_w_q_sans:           byte "sans-serif", 0
_sf_w_q_serif:          byte "serif", 0
_sf_w_tok_bold:         byte "bold", 0
_sf_w_tok_italic:       byte "italic", 0
_sf_w_tok_oblique:      byte "oblique", 0
_sf_w_tok_mono:         byte "mono", 0
_sf_w_fb_m0:            byte "consola", 0
_sf_w_fb_m1:            byte "CascadiaMono", 0
_sf_w_fb_m2:            byte "CascadiaCode", 0
_sf_w_fb_m3:            byte "lucon", 0
_sf_w_fb_m4:            byte "cour", 0
_sf_w_fb_s0:            byte "segoeui", 0
_sf_w_fb_s1:            byte "arial", 0
_sf_w_fb_s2:            byte "tahoma", 0
_sf_w_fb_r0:            byte "georgia", 0
_sf_w_fb_r1:            byte "times", 0
_sf_w_fb_r2:            byte "cambria", 0
align 4

else

align 4

// ---- Internal Helpers ----

// _sysfont_is_reg_file(arg0=path) -> ret0=1 if readable regular file (S_IFREG), else 0
_sysfont_is_reg_file:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
        let res @ abi.ret0
        let fd @ abi.s0, ok @ abi.s1
        frame save abi.s0, abi.s1, locals(st: sys.LinuxStat), align 16
            ok = 0
            if a0 ~= 0 then
                a1 = a0
                a0 = sys.AT_FDCWD
                movi @a2, sys.O_RDONLY | sys.O_NONBLOCK | sys.O_CLOEXEC
                if_arch x86
                    xor r10d, r10d
                    sys_trap sys.SYS_OPENAT
                elseif_arch aarch64
                    mov @a3, 0
                    sys_trap sys.SYS_OPENAT
                end
                if res >=s 0 then
                    fd = res
                    a0 = fd
                    addr_stack @a1, frame.st
                    if_arch x86
                        sys_trap sys.SYS_FSTAT
                    elseif_arch aarch64
                        sys_trap sys.SYS_FSTAT
                    end
                    if res >=s 0 then
                        a0 = mem32[stack + frame.st + sys.LinuxStat.st_mode]
                        movi @a1, sys.S_IFMT
                        a0 &= a1
                        movi @a1, sys.S_IFREG
                        if a0 == a1 then
                            ok = 1
                        end
                    end
                    a0 = fd
                    if_arch x86
                        sys_trap sys.SYS_CLOSE
                    elseif_arch aarch64
                        sys_trap sys.SYS_CLOSE
                    end
                end
            end
            res = ok
        end
        ret
    end

// _sysfont_is_ttf_or_ttc(arg0=path) -> ret0=1 if ends with .ttf or .ttc (case-insensitive)
_sysfont_is_ttf_or_ttc:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, res @ abi.ret0
        let p @ abi.s0
        frame save abi.lr, abi.s0, align 16
            p = a0
            addr.near @a1, _sf_ext_ttf
            invoke str.ends_with_ci
            if res == 0 then
                a0 = p
                addr.near @a1, _sf_ext_ttc
                invoke str.ends_with_ci
            end
        end
        ret
    end

// _sysfont_span_eq_cstr(arg0=ptr, arg1=len, arg2=cstr) -> ret0=1 if exact match, else 0
_sysfont_span_eq_cstr:
    do
        let ptr @ abi.arg0, slen @ abi.arg1, target @ abi.arg2
        let i @ abi.arg3, c1 @ abi.arg4, c2 @ abi.arg5, res @ abi.ret0
        i = 0
        while i <u slen do
            c1 = mem8[ptr + i]
            c2 = mem8[target + i]
            if c2 == 0 then
                res = 0
                ret
            end
            if c1 ~= c2 then
                res = 0
                ret
            end
            i += 1
        end
        c2 = mem8[target + slen]
        if c2 == 0 then
            res = 1
        else
            res = 0
        end
        ret
    end

// _sysfont_span_eq_cstr_ci(arg0=ptr, arg1=len, arg2=cstr) -> ret0=1 if ASCII case-insensitive match
_sysfont_span_eq_cstr_ci:
    do
        let ptr @ abi.arg0, slen @ abi.arg1, target @ abi.arg2
        let i @ abi.arg3, c1 @ abi.arg4, c2 @ abi.arg5
        let t0 @ abi.t0, res @ abi.ret0
        i = 0
        while i <u slen do
            c1 = mem8[ptr + i]
            c2 = mem8[target + i]
            if c2 == 0 then
                res = 0
                ret
            end
            t0 = c1
            t0 -= 65
            if t0 <=u 25 then
                c1 += 32
            end
            t0 = c2
            t0 -= 65
            if t0 <=u 25 then
                c2 += 32
            end
            if c1 ~= c2 then
                res = 0
                ret
            end
            i += 1
        end
        c2 = mem8[target + slen]
        if c2 == 0 then
            res = 1
        else
            res = 0
        end
        ret
    end

// _sysfont_conf_cmp(arg0=a, arg1=b) -> ret0=<0 if a<b, 0 if a==b, >0 if a>b
// Orders numeric-prefixed filenames by numeric prefix first, then bytewise str.cmp tie-breaker.
_sysfont_conf_cmp:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
        let a4 @ abi.arg4, a5 @ abi.arg5, t0 @ abi.t0, res @ abi.ret0
        let pa @ abi.s0, pb @ abi.s1
        frame save abi.lr, abi.s0, abi.s1, align 16
            pa = a0
            pb = a1

            // Parse optional leading unsigned decimal integer from a -> (a2=has_a, a3=val_a)
            a2 = 0
            a3 = 0
            a4 = 0
            while a4 <u 18 do
                a5 = mem8[pa + a4]
                t0 = a5
                t0 -= '0'
                if t0 >u 9 then
                    break
                end
                a2 = 1
                a5 = a3
                a5 <<= 3
                a3 += a3
                a3 += a5
                a3 += t0
                a4 += 1
            end

            // Parse optional leading unsigned decimal integer from b -> (a4=has_b, a5=val_b)
            a4 = 0
            a5 = 0
            a0 = 0
            while a0 <u 18 do
                a1 = mem8[pb + a0]
                t0 = a1
                t0 -= '0'
                if t0 >u 9 then
                    break
                end
                a4 = 1
                a1 = a5
                a1 <<= 3
                a5 += a5
                a5 += a1
                a5 += t0
                a0 += 1
            end

            if a2 ~= a4 then
                if a2 ~= 0 then
                    res = -1
                else
                    res = 1
                end
            elseif a2 ~= 0 then
                if a3 <u a5 then
                    res = -1
                elseif a3 >u a5 then
                    res = 1
                else
                    a0 = pa
                    a1 = pb
                    invoke str.cmp
                end
            else
                a0 = pa
                a1 = pb
                invoke str.cmp
            end
        end
        ret
    end

// _sysfont_score_face(arg0=basename) -> (ret0=reg_score, ret1=bold_score)
// Scores Regular (never picks Bold; prefers upright Regular/Book/Medium over neutral over Light/Thin/Condensed over Italic/Oblique)
// and Bold (requires "bold", "-bd", or "bd."; prefers upright Bold over SemiBold/ExtraBold/Italic/Oblique).
_sysfont_score_face:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1
        let res @ abi.ret0, res1 @ abi.ret1
        let base @ abi.s0, flags_s @ abi.s1, reg_s @ abi.s2, bold_s @ abi.s3
        // flags_s bits: 1=bold, 2=italic, 4=regular, 8=light, 16=semibold_ext
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, align 16
            base = a0
            flags_s = 0

            // Bold detection: "bold", "-bd", "bd."
            a0 = base
            addr.near @a1, _sf_tok_bold
            invoke str.contains_ci
            if res == 0 then
                a0 = base
                addr.near @a1, _sf_tok_dash_bd
                invoke str.contains_ci
            end
            if res == 0 then
                a0 = base
                addr.near @a1, _sf_tok_bd_dot
                invoke str.contains_ci
            end
            if res ~= 0 then
                flags_s |= 1
            end

            // Italic / Oblique detection
            a0 = base
            addr.near @a1, _sf_tok_italic
            invoke str.contains_ci
            if res == 0 then
                a0 = base
                addr.near @a1, _sf_tok_oblique
                invoke str.contains_ci
            end
            if res ~= 0 then
                flags_s |= 2
            end

            // Regular / Book / Medium detection
            a0 = base
            addr.near @a1, _sf_tok_regular
            invoke str.contains_ci
            if res == 0 then
                a0 = base
                addr.near @a1, _sf_tok_book
                invoke str.contains_ci
            end
            if res == 0 then
                a0 = base
                addr.near @a1, _sf_tok_medium
                invoke str.contains_ci
            end
            if res ~= 0 then
                flags_s |= 4
            end

            // Light / Thin / Condensed detection
            a0 = base
            addr.near @a1, _sf_tok_light
            invoke str.contains_ci
            if res == 0 then
                a0 = base
                addr.near @a1, _sf_tok_thin
                invoke str.contains_ci
            end
            if res == 0 then
                a0 = base
                addr.near @a1, _sf_tok_condensed
                invoke str.contains_ci
            end
            if res ~= 0 then
                flags_s |= 8
            end

            // SemiBold / ExtraBold / DemiBold / UltraBold detection
            a0 = base
            addr.near @a1, _sf_tok_semibold
            invoke str.contains_ci
            if res == 0 then
                a0 = base
                addr.near @a1, _sf_tok_extrabold
                invoke str.contains_ci
            end
            if res == 0 then
                a0 = base
                addr.near @a1, _sf_tok_demibold
                invoke str.contains_ci
            end
            if res == 0 then
                a0 = base
                addr.near @a1, _sf_tok_ultrabold
                invoke str.contains_ci
            end
            if res ~= 0 then
                flags_s |= 16
            end

            // Compute reg_score (0 if bold)
            reg_s = 0
            a0 = flags_s
            a0 &= 1
            if a0 == 0 then
                a0 = flags_s
                a0 &= 2
                if a0 ~= 0 then
                    // Italic / Oblique
                    reg_s = 20
                    a1 = flags_s
                    a1 &= 8
                    if a1 ~= 0 then
                        reg_s = 10
                    end
                else
                    // Upright non-bold
                    a1 = flags_s
                    a1 &= 8
                    if a1 ~= 0 then
                        reg_s = 40
                    else
                        a1 = flags_s
                        a1 &= 4
                        if a1 ~= 0 then
                            reg_s = 80
                        else
                            reg_s = 60
                        end
                    end
                end
            end

            // Compute bold_score (requires bold flag)
            bold_s = 0
            a0 = flags_s
            a0 &= 1
            if a0 ~= 0 then
                bold_s = 80
                a1 = flags_s
                a1 &= 16
                if a1 ~= 0 then
                    bold_s -= 25
                end
                a1 = flags_s
                a1 &= 2
                if a1 ~= 0 then
                    bold_s -= 40
                end
                a1 = flags_s
                a1 &= 8
                if a1 ~= 0 then
                    bold_s -= 10
                end
                if bold_s <s 1 then
                    bold_s = 1
                end
            end

            res = reg_s
            res1 = bold_s
        end
        ret
    end

// _sysfont_scan_roots(arg0=envp, arg1=family_cstr, arg2=out_reg_path, arg3=out_bold_path, arg4=cap) -> ret0=1 if found, else 0
// Scans $XDG_DATA_HOME/fonts, $HOME/.local/share/fonts, $HOME/.fonts, /usr/local/share/fonts, /usr/share/fonts.
// Copies Regular into out_bold_path when Bold was requested and missing.
_sysfont_scan_roots:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4
        let res @ abi.ret0
        let envp @ abi.s0, fam @ abi.s1, out_reg @ abi.s2, out_bold @ abi.s3, cap @ abi.s4, idx @ abi.s5
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, abi.s5, locals(dir_buf: u8[512], found_v: u64), align 16
            envp = a0
            fam = a1
            out_reg = a2
            out_bold = a3
            cap = a4
            a0 = 0
            mem64[stack + frame.found_v] = a0
            idx = 0
            while idx <u 5 do
                a0 = 0
                if idx == 0 then
                    // $XDG_DATA_HOME/fonts
                    a0 = envp
                    addr.near @a1, _sf_env_xdg_data
                    invoke cli.env_get
                    if res ~= 0 then
                        a1 = mem8[res]
                        if a1 ~= 0 then
                            a1 = res
                            addr_stack @a0, frame.dir_buf
                            addr.near @a2, _sf_sub_fonts
                            movi @a3, 512
                            invoke str.path_join
                            if res ~= 0 then
                                addr_stack @a0, frame.dir_buf
                            else
                                a0 = 0
                            end
                        else
                            a0 = 0
                        end
                    else
                        a0 = 0
                    end
                elseif idx == 1 then
                    // $HOME/.local/share/fonts
                    a0 = envp
                    addr.near @a1, _sf_env_home
                    invoke cli.env_get
                    if res ~= 0 then
                        a1 = mem8[res]
                        if a1 ~= 0 then
                            a1 = res
                            addr_stack @a0, frame.dir_buf
                            addr.near @a2, _sf_sub_local_fonts
                            movi @a3, 512
                            invoke str.path_join
                            if res ~= 0 then
                                addr_stack @a0, frame.dir_buf
                            else
                                a0 = 0
                            end
                        else
                            a0 = 0
                        end
                    else
                        a0 = 0
                    end
                elseif idx == 2 then
                    // $HOME/.fonts
                    a0 = envp
                    addr.near @a1, _sf_env_home
                    invoke cli.env_get
                    if res ~= 0 then
                        a1 = mem8[res]
                        if a1 ~= 0 then
                            a1 = res
                            addr_stack @a0, frame.dir_buf
                            addr.near @a2, _sf_sub_dot_fonts
                            movi @a3, 512
                            invoke str.path_join
                            if res ~= 0 then
                                addr_stack @a0, frame.dir_buf
                            else
                                a0 = 0
                            end
                        else
                            a0 = 0
                        end
                    else
                        a0 = 0
                    end
                elseif idx == 3 then
                    addr.near @a0, _sf_root_usr_local
                else
                    addr.near @a0, _sf_root_usr_share
                end

                if a0 ~= 0 then
                    if out_bold ~= 0 then
                        a1 = 0
                        mem8[out_bold] = a1
                    end
                    a1 = fam
                    a2 = out_reg
                    a3 = out_bold
                    a4 = cap
                    invoke sysfont_scan_dir
                    if res == 1 then
                        if out_bold ~= 0 then
                            a0 = mem8[out_bold]
                            if a0 == 0 then
                                a0 = out_bold
                                a1 = out_reg
                                a2 = cap
                                invoke str.copy_z
                            end
                        end
                        a0 = 1
                        mem64[stack + frame.found_v] = a0
                        break
                    end
                end
                idx += 1
            end
            res = mem64[stack + frame.found_v]
            if res == 0 then
                if out_bold ~= 0 then
                    a0 = 0
                    mem8[out_bold] = a0
                end
            end
        end
        ret
    end

// _sysfont_try_fc_file(arg0=file_path, arg1=alias_cstr, arg2=envp, arg3=out_reg, arg4=out_bold, arg5=cap) -> ret0=1 if resolved
_sysfont_try_fc_file:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
        let res @ abi.ret0, res1 @ abi.ret1
        let alias_p @ abi.s0, envp @ abi.s1, out_reg @ abi.s2, out_bold @ abi.s3, cap @ abi.s4, ok @ abi.s5
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, abi.s5, locals(fam: u8[128], m_addr: u64, m_len: u64), align 16
            alias_p = a1
            envp = a2
            out_reg = a3
            out_bold = a4
            cap = a5
            ok = 0
            movi @a1, 262144
            invoke lfs.mmap_file_ro
            if res >s 0 then
                if res1 >u 0 then
                    mem64[stack + frame.m_addr] = res
                    mem64[stack + frame.m_len] = res1
                    a0 := res
                    a1 := res1
                    a2 = alias_p
                    addr_stack @a3, frame.fam
                    a4 = 128
                    invoke sysfont_parse_fontconfig
                    ok = res
                    a0 = mem64[stack + frame.m_addr]
                    a1 = mem64[stack + frame.m_len]
                    if_arch x86
                        sys_trap sys.SYS_MUNMAP
                    elseif_arch aarch64
                        sys_trap sys.SYS_MUNMAP
                    end
                    if ok == 1 then
                        a0 = envp
                        addr_stack @a1, frame.fam
                        a2 = out_reg
                        a3 = out_bold
                        a4 = cap
                        invoke _sysfont_scan_roots
                        ok = res
                    end
                end
            end
            res = ok
        end
        ret
    end

// ---- Public Functions ----

// sysfont_fc_match_exe(arg0=exe_path, arg1=query_cstr, arg2=envp, arg3=out_path, arg4=cap) -> ret0=1 on success, 0 on failure
sysfont_fc_match_exe:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
        let res @ abi.ret0
        let exe_p @ abi.s0, query_p @ abi.s1, envp_p @ abi.s2, out_p @ abi.s3, cap_v @ abi.s4, n @ abi.s5
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, abi.s5, locals(buf: u8[512], argv: u64[6], empty_env: u64, wstat: u64, found_v: u64), align 16
            exe_p = a0
            query_p = a1
            envp_p = a2
            out_p = a3
            cap_v = a4
            a0 = 0
            mem64[stack + frame.found_v] = a0

            if exe_p ~= 0 then
                if query_p ~= 0 then
                    if out_p ~= 0 then
                        if cap_v ~= 0 then
                            a0 = exe_p
                            invoke _sysfont_is_reg_file
                            if res == 1 then
                                // Build argv = [exe_path, "-f", "%{file}\n", "--", query_cstr, NULL]
                                mem64[stack + frame.argv] = exe_p
                                addr.near @a0, _sf_arg_f
                                mem64[stack + frame.argv + 8] = a0
                                addr.near @a0, _sf_arg_fmt
                                mem64[stack + frame.argv + 16] = a0
                                addr.near @a0, _sf_arg_dd
                                mem64[stack + frame.argv + 24] = a0
                                mem64[stack + frame.argv + 32] = query_p
                                a0 = 0
                                mem64[stack + frame.argv + 40] = a0
                                mem64[stack + frame.empty_env] = a0
                                a0 = 1
                                mem64[stack + frame.wstat] = a0

                                a0 = exe_p
                                addr_stack @a1, frame.argv
                                if envp_p ~= 0 then
                                    a2 = envp_p
                                else
                                    addr_stack @a2, frame.empty_env
                                end
                                addr_stack @a3, frame.buf
                                movi @a4, 512
                                addr_stack @a5, frame.wstat
                                invoke proc.spawn_capture
                                n = res

                                res = 0
                                a0 = mem32[stack + frame.wstat]
                                if a0:32 == 0 then
                                    if n >s 0 then
                                        movi @a1, 512
                                        if n <u a1 then
                                            // Strip trailing \r / \n
                                            addr_stack @a0, frame.buf
                                            while n >u 0 do
                                                a1 = n
                                                a1 -= 1
                                                a2 = mem8[a0 + a1]
                                                if a2 == 10 then
                                                    n = a1
                                                elseif a2 == 13 then
                                                    n = a1
                                                else
                                                    break
                                                end
                                            end
                                            if n >u 0 then
                                                // Reject embedded NUL, \n, \r
                                                a1 = 0
                                                a3 = 1
                                                while a1 <u n do
                                                    a2 = mem8[a0 + a1]
                                                    if a2 == 0 then
                                                        a3 = 0
                                                        break
                                                    elseif a2 == 10 then
                                                        a3 = 0
                                                        break
                                                    elseif a2 == 13 then
                                                        a3 = 0
                                                        break
                                                    end
                                                    a1 += 1
                                                end
                                                // Require absolute path (buf[0] == '/') and n + 1 <= cap
                                                if a3 == 1 then
                                                    a2 = mem8[a0]
                                                    if a2 == '/' then
                                                        a1 = n
                                                        a1 += 1
                                                        if a1 <=u cap_v then
                                                            a2 = 0
                                                            mem8[a0 + n] = a2
                                                            // Check .ttf / .ttc suffix
                                                            invoke _sysfont_is_ttf_or_ttc
                                                            if res == 1 then
                                                                // Validate readable regular file (rejects directories named *.ttf)
                                                                addr_stack @a0, frame.buf
                                                                invoke _sysfont_is_reg_file
                                                                if res == 1 then
                                                                    addr_stack @a0, frame.buf
                                                                    a1 = 0
                                                                    while a1 <u n do
                                                                        a2 = mem8[a0 + a1]
                                                                        mem8[out_p + a1] = a2
                                                                        a1 += 1
                                                                    end
                                                                    a2 = 0
                                                                    mem8[out_p + n] = a2
                                                                    a0 = 1
                                                                    mem64[stack + frame.found_v] = a0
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
                        end
                    end
                end
            end
            res = mem64[stack + frame.found_v]
        end
        ret
    end

// sysfont_parse_kdeglobals(arg0=buf, arg1=len, arg2=key_cstr, arg3=out_family, arg4=cap) -> ret0=1 on match, 0 else
sysfont_parse_kdeglobals:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4
        let res @ abi.ret0
        let buf @ abi.s0, blen @ abi.s1, key @ abi.s2, pos @ abi.s3, in_gen @ abi.s4, line_end @ abi.s5
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, abi.s5, locals(out_p: u64, cap_v: u64, next_pos: u64, val_start: u64, found_v: u64), align 16
            buf = a0
            blen = a1
            key = a2
            mem64[stack + frame.out_p] = a3
            mem64[stack + frame.cap_v] = a4
            a0 = 0
            mem64[stack + frame.found_v] = a0

            if buf ~= 0 then
                if blen ~= 0 then
                    if key ~= 0 then
                        if a3 ~= 0 then
                            if a4 ~= 0 then
                                a0 = mem8[key]
                                if a0 ~= 0 then
                                    pos = 0
                                    in_gen = 0
                                    while pos <u blen do
                                        // Find end of line
                                        line_end = pos
                                        while line_end <u blen do
                                            a0 = mem8[buf + line_end]
                                            if a0 == 10 then
                                                break
                                            end
                                            line_end += 1
                                        end
                                        a0 = line_end
                                        if a0 <u blen then
                                            a0 += 1
                                        end
                                        mem64[stack + frame.next_pos] = a0

                                        // Strip trailing \r
                                        if line_end >u pos then
                                            a0 = line_end
                                            a0 -= 1
                                            a1 = mem8[buf + a0]
                                            if a1 == 13 then
                                                line_end = a0
                                            end
                                        end

                                        // Trim leading spaces/tabs
                                        while pos <u line_end do
                                            a0 = mem8[buf + pos]
                                            if a0 == ' ' then
                                                pos += 1
                                            elseif a0 == 9 then
                                                pos += 1
                                            else
                                                break
                                            end
                                        end

                                        if pos <u line_end then
                                            a0 = mem8[buf + pos]
                                            if a0 == '[' then
                                                // Section header: find ']'
                                                pos += 1
                                                a1 = pos
                                                while a1 <u line_end do
                                                    a2 = mem8[buf + a1]
                                                    if a2 == ']' then
                                                        break
                                                    end
                                                    a1 += 1
                                                end
                                                if a1 <u line_end then
                                                    // Trim spaces inside [...]
                                                    while pos <u a1 do
                                                        a2 = mem8[buf + pos]
                                                        if a2 == ' ' then
                                                            pos += 1
                                                        elseif a2 == 9 then
                                                            pos += 1
                                                        else
                                                            break
                                                        end
                                                    end
                                                    while a1 >u pos do
                                                        a2 = a1
                                                        a2 -= 1
                                                        a3 = mem8[buf + a2]
                                                        if a3 == ' ' then
                                                            a1 = a2
                                                        elseif a3 == 9 then
                                                            a1 = a2
                                                        else
                                                            break
                                                        end
                                                    end
                                                    a0 = buf
                                                    a0 += pos
                                                    a1 -= pos
                                                    addr.near @a2, _sf_sec_general
                                                    invoke _sysfont_span_eq_cstr
                                                    in_gen = res
                                                    res = 0
                                                else
                                                    in_gen = 0
                                                end
                                            elseif a0 == '#' then
                                                // comment
                                            elseif a0 == ';' then
                                                // comment
                                            elseif in_gen == 1 then
                                                // Match key_cstr at line start
                                                a1 = 0
                                                a4 = 1
                                                repeat
                                                    a2 = mem8[key + a1]
                                                    if a2 == 0 then
                                                        break
                                                    end
                                                    a3 = pos
                                                    a3 += a1
                                                    if a3 >=u line_end then
                                                        a4 = 0
                                                        break
                                                    end
                                                    a0 = mem8[buf + a3]
                                                    if a0 ~= a2 then
                                                        a4 = 0
                                                        break
                                                    end
                                                    a1 += 1
                                                until a1 <s 0

                                                if a4 == 1 then
                                                    pos += a1
                                                    // Skip optional spaces/tabs before '='
                                                    while pos <u line_end do
                                                        a0 = mem8[buf + pos]
                                                        if a0 == ' ' then
                                                            pos += 1
                                                        elseif a0 == 9 then
                                                            pos += 1
                                                        else
                                                            break
                                                        end
                                                    end
                                                    if pos <u line_end then
                                                        a0 = mem8[buf + pos]
                                                        if a0 == '=' then
                                                            pos += 1
                                                            // Skip optional spaces/tabs after '='
                                                            while pos <u line_end do
                                                                a0 = mem8[buf + pos]
                                                                if a0 == ' ' then
                                                                    pos += 1
                                                                elseif a0 == 9 then
                                                                    pos += 1
                                                                else
                                                                    break
                                                                end
                                                            end
                                                            mem64[stack + frame.val_start] = pos
                                                            // Scan to first ',' or line_end
                                                            a1 = pos
                                                            while a1 <u line_end do
                                                                a0 = mem8[buf + a1]
                                                                if a0 == ',' then
                                                                    break
                                                                end
                                                                a1 += 1
                                                            end
                                                            // Trim trailing spaces/tabs
                                                            while a1 >u pos do
                                                                a2 = a1
                                                                a2 -= 1
                                                                a0 = mem8[buf + a2]
                                                                if a0 == ' ' then
                                                                    a1 = a2
                                                                elseif a0 == 9 then
                                                                    a1 = a2
                                                                else
                                                                    break
                                                                end
                                                            end
                                                            a1 -= pos
                                                            if a1 >u 0 then
                                                                a2 = a1
                                                                a2 += 1
                                                                a3 = mem64[stack + frame.cap_v]
                                                                if a2 >u a3 then
                                                                    res = 0
                                                                    break
                                                                end
                                                                a3 = mem64[stack + frame.out_p]
                                                                a4 = mem64[stack + frame.val_start]
                                                                a0 = 0
                                                                while a0 <u a1 do
                                                                    a2 = a4
                                                                    a2 += a0
                                                                    a2 = mem8[buf + a2]
                                                                    mem8[a3 + a0] = a2
                                                                    a0 += 1
                                                                end
                                                                a2 = 0
                                                                mem8[a3 + a1] = a2
                                                                a0 = 1
                                                                mem64[stack + frame.found_v] = a0
                                                                break
                                                            end
                                                        end
                                                    end
                                                end
                                            end
                                        end
                                        pos = mem64[stack + frame.next_pos]
                                    end
                                end
                            end
                        end
                    end
                end
            end
            res = mem64[stack + frame.found_v]
        end
        ret
    end

// sysfont_parse_fontconfig(arg0=buf, arg1=len, arg2=alias_cstr, arg3=out_family, arg4=cap) -> ret0=1 on match, 0 else
sysfont_parse_fontconfig:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4
        let res @ abi.ret0
        let buf @ abi.s0, blen @ abi.s1, alias_p @ abi.s2, pos @ abi.s3, state @ abi.s4, tstart @ abi.s5
        // state bits: 1=in_alias, 2=matched_alias, 4=in_prefer
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, abi.s5, locals(out_p: u64, cap_v: u64, is_close: u64, is_self: u64, name_start: u64, name_len: u64, found_v: u64), align 16
            buf = a0
            blen = a1
            alias_p = a2
            mem64[stack + frame.out_p] = a3
            mem64[stack + frame.cap_v] = a4
            a0 = 0
            mem64[stack + frame.found_v] = a0

            if buf ~= 0 then
                if blen ~= 0 then
                    if alias_p ~= 0 then
                        if a3 ~= 0 then
                            if a4 ~= 0 then
                                a0 = mem8[alias_p]
                                if a0 ~= 0 then
                                    pos = 0
                                    state = 0
                                    while pos <u blen do
                                        // Find next '<'
                                        while pos <u blen do
                                            a0 = mem8[buf + pos]
                                            if a0 == '<' then
                                                break
                                            end
                                            pos += 1
                                        end
                                        if pos >=u blen then
                                            break
                                        end

                                        // Check for XML comment "<!-- ... -->"
                                        a0 = pos
                                        a0 += 4
                                        a4 = 0
                                        if a0 <=u blen then
                                            a2 = buf
                                            a2 += pos
                                            a1 = mem8[a2 + 1]
                                            if a1 == '!' then
                                                a1 = mem8[a2 + 2]
                                                if a1 == '-' then
                                                    a1 = mem8[a2 + 3]
                                                    if a1 == '-' then
                                                        a4 = 1
                                                    end
                                                end
                                            end
                                        end
                                        if a4 == 1 then
                                            pos += 4
                                            while pos <u blen do
                                                a0 = pos
                                                a0 += 3
                                                if a0 >u blen then
                                                    pos = blen
                                                    break
                                                end
                                                a2 = buf
                                                a2 += pos
                                                a1 = mem8[a2]
                                                if a1 == '-' then
                                                    a1 = mem8[a2 + 1]
                                                    if a1 == '-' then
                                                        a1 = mem8[a2 + 2]
                                                        if a1 == '>' then
                                                            pos += 3
                                                            break
                                                        end
                                                    end
                                                end
                                                pos += 1
                                            end
                                        else
                                            pos += 1
                                            if pos >=u blen then
                                                break
                                            end
                                            a0 = mem8[buf + pos]
                                            // Skip processing instructions <?...?> or <!DOCTYPE ...>
                                            if a0 == '?' then
                                                while pos <u blen do
                                                    a1 = mem8[buf + pos]
                                                    pos += 1
                                                    if a1 == '>' then
                                                        break
                                                    end
                                                end
                                            elseif a0 == '!' then
                                                while pos <u blen do
                                                    a1 = mem8[buf + pos]
                                                    pos += 1
                                                    if a1 == '>' then
                                                        break
                                                    end
                                                end
                                            else
                                                a1 = 0
                                                if a0 == '/' then
                                                    a1 = 1
                                                    pos += 1
                                                end
                                                mem64[stack + frame.is_close] = a1

                                                // Skip whitespace before tag name
                                                while pos <u blen do
                                                    a0 = mem8[buf + pos]
                                                    if a0 == ' ' then
                                                        pos += 1
                                                    elseif a0 == 9 then
                                                        pos += 1
                                                    elseif a0 == 10 then
                                                        pos += 1
                                                    elseif a0 == 13 then
                                                        pos += 1
                                                    else
                                                        break
                                                    end
                                                end

                                                // Capture tag name
                                                mem64[stack + frame.name_start] = pos
                                                tstart = pos
                                                while pos <u blen do
                                                    a0 = mem8[buf + pos]
                                                    if a0 == ' ' then
                                                        break
                                                    elseif a0 == 9 then
                                                        break
                                                    elseif a0 == 10 then
                                                        break
                                                    elseif a0 == 13 then
                                                        break
                                                    elseif a0 == '>' then
                                                        break
                                                    elseif a0 == '/' then
                                                        break
                                                    end
                                                    pos += 1
                                                end
                                                a0 = pos
                                                a0 -= tstart
                                                mem64[stack + frame.name_len] = a0

                                                // Scan to '>' respecting quotes; detect self-closing '/>'
                                                a1 = 0
                                                mem64[stack + frame.is_self] = a1
                                                while pos <u blen do
                                                    a0 = mem8[buf + pos]
                                                    if a0 == '>' then
                                                        pos += 1
                                                        break
                                                    elseif a0 == 34 then
                                                        // Double-quoted attr
                                                        pos += 1
                                                        while pos <u blen do
                                                            a2 = mem8[buf + pos]
                                                            pos += 1
                                                            if a2 == 34 then
                                                                break
                                                            end
                                                        end
                                                    elseif a0 == 39 then
                                                        // Single-quoted attr
                                                        pos += 1
                                                        while pos <u blen do
                                                            a2 = mem8[buf + pos]
                                                            pos += 1
                                                            if a2 == 39 then
                                                                break
                                                            end
                                                        end
                                                    else
                                                        if a0 == '/' then
                                                            a2 = pos
                                                            a2 += 1
                                                            if a2 <u blen then
                                                                a3 = mem8[buf + a2]
                                                                if a3 == '>' then
                                                                    a1 = 1
                                                                    mem64[stack + frame.is_self] = a1
                                                                end
                                                            end
                                                        end
                                                        pos += 1
                                                    end
                                                end

                                                a1 = mem64[stack + frame.is_self]
                                                if a1 == 0 then
                                                    // Check tag == "alias"
                                                    a0 = mem64[stack + frame.name_start]
                                                    a0 += buf
                                                    a1 = mem64[stack + frame.name_len]
                                                    addr.near @a2, _sf_tag_alias
                                                    invoke _sysfont_span_eq_cstr
                                                    if res == 1 then
                                                        res = 0
                                                        a0 = mem64[stack + frame.is_close]
                                                        if a0 == 0 then
                                                            state = 1
                                                        else
                                                            state = 0
                                                        end
                                                    else
                                                        // Check tag == "prefer" (when in_alias)
                                                        a3 = state
                                                        a3 &= 1
                                                        if a3 ~= 0 then
                                                            a0 = mem64[stack + frame.name_start]
                                                            a0 += buf
                                                            a1 = mem64[stack + frame.name_len]
                                                            addr.near @a2, _sf_tag_prefer
                                                            invoke _sysfont_span_eq_cstr
                                                            if res == 1 then
                                                                res = 0
                                                                a0 = mem64[stack + frame.is_close]
                                                                if a0 == 0 then
                                                                    state |= 4
                                                                else
                                                                    a1 = -5
                                                                    state &= a1
                                                                end
                                                            else
                                                                // Check opening <family ...>
                                                                a0 = mem64[stack + frame.is_close]
                                                                if a0 == 0 then
                                                                    a0 = mem64[stack + frame.name_start]
                                                                    a0 += buf
                                                                    a1 = mem64[stack + frame.name_len]
                                                                    addr.near @a2, _sf_tag_family
                                                                    invoke _sysfont_span_eq_cstr
                                                                    if res == 1 then
                                                                        res = 0
                                                                        tstart = pos
                                                                        while pos <u blen do
                                                                            a0 = mem8[buf + pos]
                                                                            if a0 == '<' then
                                                                                break
                                                                            end
                                                                            pos += 1
                                                                        end
                                                                        a1 = pos
                                                                        // Trim leading whitespace
                                                                        while tstart <u a1 do
                                                                            a0 = mem8[buf + tstart]
                                                                            if a0 == ' ' then
                                                                                tstart += 1
                                                                            elseif a0 == 9 then
                                                                                tstart += 1
                                                                            elseif a0 == 10 then
                                                                                tstart += 1
                                                                            elseif a0 == 13 then
                                                                                tstart += 1
                                                                            else
                                                                                break
                                                                            end
                                                                        end
                                                                        // Trim trailing whitespace
                                                                        while a1 >u tstart do
                                                                            a2 = a1
                                                                            a2 -= 1
                                                                            a0 = mem8[buf + a2]
                                                                            if a0 == ' ' then
                                                                                a1 = a2
                                                                            elseif a0 == 9 then
                                                                                a1 = a2
                                                                            elseif a0 == 10 then
                                                                                a1 = a2
                                                                            elseif a0 == 13 then
                                                                                a1 = a2
                                                                            else
                                                                                break
                                                                            end
                                                                        end
                                                                        a1 -= tstart
                                                                        if a1 >u 0 then
                                                                            a3 = state
                                                                            a3 &= 4
                                                                            if a3 == 0 then
                                                                                // Outside <prefer>: match alias_cstr
                                                                                a0 = buf
                                                                                a0 += tstart
                                                                                a2 = alias_p
                                                                                invoke _sysfont_span_eq_cstr_ci
                                                                                if res == 1 then
                                                                                    state |= 2
                                                                                end
                                                                                res = 0
                                                                            else
                                                                                // Inside <prefer>: if matched_alias, extract first != alias_cstr
                                                                                a3 = state
                                                                                a3 &= 2
                                                                                if a3 ~= 0 then
                                                                                    mem64[stack + frame.name_len] = a1
                                                                                    a0 = buf
                                                                                    a0 += tstart
                                                                                    a2 = alias_p
                                                                                    invoke _sysfont_span_eq_cstr_ci
                                                                                    if res == 0 then
                                                                                        a1 = mem64[stack + frame.name_len]
                                                                                        a2 = a1
                                                                                        a2 += 1
                                                                                        a3 = mem64[stack + frame.cap_v]
                                                                                        if a2 >u a3 then
                                                                                            res = 0
                                                                                            break
                                                                                        end
                                                                                        a3 = mem64[stack + frame.out_p]
                                                                                        a0 = 0
                                                                                        while a0 <u a1 do
                                                                                            a2 = tstart
                                                                                            a2 += a0
                                                                                            a2 = mem8[buf + a2]
                                                                                            mem8[a3 + a0] = a2
                                                                                            a0 += 1
                                                                                        end
                                                                                        a2 = 0
                                                                                        mem8[a3 + a1] = a2
                                                                                        a0 = 1
                                                                                        mem64[stack + frame.found_v] = a0
                                                                                        break
                                                                                    end
                                                                                    res = 0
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
                                        end
                                    end
                                end
                            end
                        end
                    end
                end
            end
            res = mem64[stack + frame.found_v]
        end
        ret
    end

// sysfont_scan_confd(arg0=conf_d_path, arg1=alias_cstr, arg2=out_family, arg3=cap) -> ret0=1 on match, 0 else
// Heapless min-selection scan over conf_d_path/*.conf ordered by numeric prefix first, then str.cmp.
sysfont_scan_confd:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4
        let res @ abi.ret0, res1 @ abi.ret1
        let dir_p @ abi.s0, count @ abi.s1, has_prev @ abi.s2, has_best @ abi.s3, dirfd @ abi.s4, nread @ abi.s5
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, abi.s5, locals(prev_name: u8[256], best_name: u8[256], full_path: u8[512], dent_buf: u8[2048], alias_p: u64, out_p: u64, cap_v: u64, off: u64, reclen: u64, m_addr: u64, m_len: u64, found_v: u64), align 16
            dir_p = a0
            mem64[stack + frame.alias_p] = a1
            mem64[stack + frame.out_p] = a2
            mem64[stack + frame.cap_v] = a3
            a0 = 0
            mem64[stack + frame.found_v] = a0

            if dir_p ~= 0 then
                if a1 ~= 0 then
                    if a2 ~= 0 then
                        if a3 ~= 0 then
                            count = 0
                            has_prev = 0
                            while count <u 128 do
                                // Open conf_d_path directory
                                a0 = sys.AT_FDCWD
                                a1 = dir_p
                                movi @a2, sys.O_RDONLY | sys.O_DIRECTORY | sys.O_CLOEXEC
                                if_arch x86
                                    xor r10d, r10d
                                    sys_trap sys.SYS_OPENAT
                                elseif_arch aarch64
                                    mov @a3, 0
                                    sys_trap sys.SYS_OPENAT
                                end
                                if res <s 0 then
                                    res = 0
                                    break
                                end
                                dirfd = res
                                has_best = 0

                                // Scan all dirents to find minimum *.conf strictly > prev_name
                                repeat
                                    a0 = dirfd
                                    addr_stack @a1, frame.dent_buf
                                    movi @a2, 2048
                                    invoke lfs.getdents64
                                    if res <=s 0 then
                                        break
                                    end
                                    nread = res
                                    a0 = 0
                                    mem64[stack + frame.off] = a0
                                    while a0 <u nread do
                                        addr_stack @a1, frame.dent_buf
                                        a1 += a0
                                        a2 = mem16[a1 + lfs.LinuxDirent64.d_reclen]
                                        if a2 == 0 then
                                            break
                                        end
                                        mem64[stack + frame.reclen] = a2
                                        // name = a1 + LinuxDirent64.SIZE
                                        a0 = a1
                                        a0 += lfs.LinuxDirent64.SIZE
                                        addr.near @a1, _sf_ext_conf
                                        invoke str.ends_with_ci
                                        if res == 1 then
                                            a0 = mem64[stack + frame.off]
                                            addr_stack @a1, frame.dent_buf
                                            a0 += a1
                                            a0 += lfs.LinuxDirent64.SIZE
                                            invoke str.len
                                            if res <u 256 then
                                                a4 = 1
                                                if has_prev == 1 then
                                                    a0 = mem64[stack + frame.off]
                                                    addr_stack @a1, frame.dent_buf
                                                    a0 += a1
                                                    a0 += lfs.LinuxDirent64.SIZE
                                                    addr_stack @a1, frame.prev_name
                                                    invoke _sysfont_conf_cmp
                                                    if res <=s 0 then
                                                        a4 = 0
                                                    end
                                                end
                                                if a4 == 1 then
                                                    if has_best == 1 then
                                                        a0 = mem64[stack + frame.off]
                                                        addr_stack @a1, frame.dent_buf
                                                        a0 += a1
                                                        a0 += lfs.LinuxDirent64.SIZE
                                                        addr_stack @a1, frame.best_name
                                                        invoke _sysfont_conf_cmp
                                                        if res >=s 0 then
                                                            a4 = 0
                                                        end
                                                    end
                                                end
                                                if a4 == 1 then
                                                    addr_stack @a0, frame.best_name
                                                    a1 = mem64[stack + frame.off]
                                                    addr_stack @a2, frame.dent_buf
                                                    a1 += a2
                                                    a1 += lfs.LinuxDirent64.SIZE
                                                    a2 = 256
                                                    invoke str.copy_z
                                                    has_best = 1
                                                end
                                            end
                                        end
                                        a0 = mem64[stack + frame.off]
                                        a2 = mem64[stack + frame.reclen]
                                        a0 += a2
                                        mem64[stack + frame.off] = a0
                                    end
                                until nread <=s 0

                                // Close dirfd
                                a0 = dirfd
                                if_arch x86
                                    sys_trap sys.SYS_CLOSE
                                elseif_arch aarch64
                                    sys_trap sys.SYS_CLOSE
                                end

                                if has_best == 0 then
                                    res = 0
                                    break
                                end

                                // prev_name = best_name
                                addr_stack @a0, frame.prev_name
                                addr_stack @a1, frame.best_name
                                a2 = 256
                                invoke str.copy_z
                                has_prev = 1
                                count += 1

                                // Build full_path and parse
                                addr_stack @a0, frame.full_path
                                a1 = dir_p
                                addr_stack @a2, frame.best_name
                                movi @a3, 512
                                invoke str.path_join
                                if res ~= 0 then
                                    addr_stack @a0, frame.full_path
                                    movi @a1, 262144
                                    invoke lfs.mmap_file_ro
                                    if res >s 0 then
                                        if res1 >u 0 then
                                            mem64[stack + frame.m_addr] = res
                                            mem64[stack + frame.m_len] = res1
                                            a0 := res
                                            a1 := res1
                                            a2 = mem64[stack + frame.alias_p]
                                            a3 = mem64[stack + frame.out_p]
                                            a4 = mem64[stack + frame.cap_v]
                                            invoke sysfont_parse_fontconfig
                                            nread = res
                                            a0 = mem64[stack + frame.m_addr]
                                            a1 = mem64[stack + frame.m_len]
                                            if_arch x86
                                                sys_trap sys.SYS_MUNMAP
                                            elseif_arch aarch64
                                                sys_trap sys.SYS_MUNMAP
                                            end
                                            if nread == 1 then
                                                a0 = 1
                                                mem64[stack + frame.found_v] = a0
                                                break
                                            end
                                        end
                                    end
                                end
                            end
                        end
                    end
                end
            end
            res = mem64[stack + frame.found_v]
        end
        ret
    end

// sysfont_scan_dir(arg0=dir_path, arg1=family_cstr, arg2=out_reg_path, arg3=out_bold_path, arg4=cap) -> ret0=1 if Regular found, else 0
sysfont_scan_dir:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4
        let res @ abi.ret0, res1 @ abi.ret1
        let fam @ abi.s0, out_reg @ abi.s1, out_bold @ abi.s2, cap_v @ abi.s3, best_reg @ abi.s4, best_bold @ abi.s5
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, abi.s5, locals(scratch: u8[3584], walker: lfs.DirWalker, ent: lfs.DirWalkEntry, fam_mono: u64, cur_path: u64, cur_base: u64), align 16
            fam = a1
            out_reg = a2
            out_bold = a3
            cap_v = a4
            best_reg = 0
            best_bold = 0

            if a0 ~= 0 then
                if fam ~= 0 then
                    if out_reg ~= 0 then
                        if cap_v ~= 0 then
                            a1 = mem8[fam]
                            if a1 ~= 0 then
                                // Init DirWalker (max_depth = 6)
                                a1 = a0
                                addr_stack @a0, frame.walker
                                addr_stack @a2, frame.scratch
                                movi @a3, 3584
                                a4 = 6
                                invoke lfs.dir_walk_init
                                if res == 0 then
                                    // Check if family_cstr mentions "mono"
                                    a0 = fam
                                    addr.near @a1, _sf_tok_mono
                                    invoke str.contains_ci
                                    mem64[stack + frame.fam_mono] = res

                                    repeat
                                        addr_stack @a0, frame.walker
                                        addr_stack @a1, frame.ent
                                        invoke lfs.dir_walk_next
                                        if res <=s 0 then
                                            break
                                        end

                                        // Skip known directories
                                        a0 = mem8[stack + frame.ent + lfs.DirWalkEntry.d_type]
                                        if a0 ~= sys.DT_DIR then
                                            a1 = mem64[stack + frame.ent + lfs.DirWalkEntry.path_ptr]
                                            a2 = mem32[stack + frame.ent + lfs.DirWalkEntry.path_len]
                                            a2 += 1
                                            if a2 <=u cap_v then
                                                mem64[stack + frame.cur_path] = a1
                                                a0 = a1
                                                invoke _sysfont_is_ttf_or_ttc
                                                if res == 1 then
                                                    // Extract basename (after last '/')
                                                    a0 = mem64[stack + frame.cur_path]
                                                    a1 = a0
                                                    a2 = mem8[a0]
                                                    while a2 ~= 0 do
                                                        if a2 == '/' then
                                                            a1 = a0
                                                            a1 += 1
                                                        end
                                                        a0 += 1
                                                        a2 = mem8[a0]
                                                    end
                                                    mem64[stack + frame.cur_base] = a1

                                                    // Match family_cstr against basename
                                                    a0 = a1
                                                    a1 = fam
                                                    invoke str.contains_ci_norm
                                                    if res == 1 then
                                                        // Prevent "Noto Sans" from matching "NotoSansMono"
                                                        a0 = mem64[stack + frame.fam_mono]
                                                        if a0 == 0 then
                                                            a0 = mem64[stack + frame.cur_base]
                                                            addr.near @a1, _sf_tok_mono
                                                            invoke str.contains_ci
                                                            if res == 1 then
                                                                a3 = 0
                                                            else
                                                                a3 = 1
                                                            end
                                                        else
                                                            a3 = 1
                                                        end
                                                        if a3 == 1 then
                                                            // Validate readable regular file (accepts symlinked .ttf, rejects .ttf dirs)
                                                            a0 = mem64[stack + frame.cur_path]
                                                            invoke _sysfont_is_reg_file
                                                            if res == 1 then
                                                                a0 = mem64[stack + frame.cur_base]
                                                                invoke _sysfont_score_face
                                                                if res >u best_reg then
                                                                    best_reg = res
                                                                    a0 = out_reg
                                                                    a1 = mem64[stack + frame.cur_path]
                                                                    a2 = cap_v
                                                                    invoke str.copy_z
                                                                elseif out_bold ~= 0 then
                                                                    if res1 >u best_bold then
                                                                        best_bold = res1
                                                                        a0 = out_bold
                                                                        a1 = mem64[stack + frame.cur_path]
                                                                        a2 = cap_v
                                                                        invoke str.copy_z
                                                                    end
                                                                end
                                                            end
                                                        end
                                                    end
                                                end
                                            end
                                        end
                                    until best_reg <s 0

                                    addr_stack @a0, frame.walker
                                    invoke lfs.dir_walk_close
                                end
                            end
                        end
                    end
                end
            end
            if best_reg ~= 0 then
                res = 1
            else
                res = 0
            end
        end
        ret
    end

// sysfont_resolve(arg0=query_cstr, arg1=envp, arg2=out_reg_path, arg3=out_bold_path, arg4=cap) -> ret0=1 on success, 0 on failure
sysfont_resolve:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
        let res @ abi.ret0, res1 @ abi.ret1
        let query @ abi.s0, envp @ abi.s1, out_reg @ abi.s2, out_bold @ abi.s3, cap_v @ abi.s4, idx @ abi.s5
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, abi.s5, locals(cfg_base: u8[256], path_buf: u8[512], fam_buf: u8[128], bold_q: u8[256], qkind: u64, done: u64, m_addr: u64, m_len: u64), align 16
            query = a0
            envp = a1
            out_reg = a2
            out_bold = a3
            cap_v = a4
            a0 = 0
            mem64[stack + frame.done] = a0

            if out_reg == 0 then
                res = 0
            elseif cap_v == 0 then
                res = 0
            else
                // Zero output buffers at entry
                a0 = 0
                mem8[out_reg] = a0
                if out_bold ~= 0 then
                    mem8[out_bold] = a0
                end

                // Default NULL or empty query to "monospace"
                if query == 0 then
                    addr.near @query, _sf_q_mono
                else
                    a0 = mem8[query]
                    if a0 == 0 then
                        addr.near @query, _sf_q_mono
                    end
                end

                // ---- Tier 1: fc-match (unless SYSFONT_NO_FCMATCH == "1") ----
                a0 = envp
                addr.near @a1, _sf_env_no_fc
                invoke cli.env_get
                a1 = 0
                if res ~= 0 then
                    a0 := res
                    addr.near @a1, _sf_str_1
                    invoke str.eq
                    a1 = res
                end

                if a1 == 0 then
                    idx = 0
                    while idx <u 4 do
                        if idx == 0 then
                            addr.near @a0, _sf_fc_exe0
                        elseif idx == 1 then
                            addr.near @a0, _sf_fc_exe1
                        elseif idx == 2 then
                            addr.near @a0, _sf_fc_exe2
                        else
                            addr.near @a0, _sf_fc_exe3
                        end
                        a1 = query
                        a2 = envp
                        a3 = out_reg
                        a4 = cap_v
                        invoke sysfont_fc_match_exe
                        if res == 1 then
                            if out_bold ~= 0 then
                                // Build "<query>:bold"
                                a0 = query
                                invoke str.len
                                a1 = res
                                a2 = a1
                                a2 += 6
                                a3 = 0
                                if a2 <=u 256 then
                                    addr_stack @a0, frame.bold_q
                                    a2 = 0
                                    while a2 <u a1 do
                                        a4 = mem8[query + a2]
                                        mem8[a0 + a2] = a4
                                        a2 += 1
                                    end
                                    a4 = ':'
                                    mem8[a0 + a2] = a4
                                    a2 += 1
                                    a4 = 'b'
                                    mem8[a0 + a2] = a4
                                    a2 += 1
                                    a4 = 'o'
                                    mem8[a0 + a2] = a4
                                    a2 += 1
                                    a4 = 'l'
                                    mem8[a0 + a2] = a4
                                    a2 += 1
                                    a4 = 'd'
                                    mem8[a0 + a2] = a4
                                    a2 += 1
                                    a4 = 0
                                    mem8[a0 + a2] = a4

                                    if idx == 0 then
                                        addr.near @a0, _sf_fc_exe0
                                    elseif idx == 1 then
                                        addr.near @a0, _sf_fc_exe1
                                    elseif idx == 2 then
                                        addr.near @a0, _sf_fc_exe2
                                    else
                                        addr.near @a0, _sf_fc_exe3
                                    end
                                    addr_stack @a1, frame.bold_q
                                    a2 = envp
                                    a3 = out_bold
                                    a4 = cap_v
                                    invoke sysfont_fc_match_exe
                                    a3 = res
                                end
                                if a3 == 0 then
                                    a0 = out_bold
                                    a1 = out_reg
                                    a2 = cap_v
                                    invoke str.copy_z
                                end
                            end
                            a0 = 1
                            mem64[stack + frame.done] = a0
                            break
                        end
                        idx += 1
                    end
                end

                // ---- Tier 2: Pure-syscall config extraction ----
                a0 = mem64[stack + frame.done]
                if a0 == 0 then
                    // Classify query: 0=monospace, 1=sans-serif, 2=serif, 3=explicit
                    a0 = query
                    addr.near @a1, _sf_q_mono
                    invoke str.eq_ci
                    if res == 1 then
                        a0 = 0
                    else
                        a0 = query
                        addr.near @a1, _sf_q_sans
                        invoke str.eq_ci
                        if res == 1 then
                            a0 = 1
                        else
                            a0 = query
                            addr.near @a1, _sf_q_serif
                            invoke str.eq_ci
                            if res == 1 then
                                a0 = 2
                            else
                                a0 = 3
                            end
                        end
                    end
                    mem64[stack + frame.qkind] = a0

                    // Compute cfg_base: absolute nonempty XDG_CONFIG_HOME, else $HOME/.config
                    a0 = 0
                    mem8[stack + frame.cfg_base] = a0
                    a0 = envp
                    addr.near @a1, _sf_env_xdg_cfg
                    invoke cli.env_get
                    a2 = 0
                    if res ~= 0 then
                        a1 = mem8[res]
                        if a1 == '/' then
                            idx = res
                            a0 := res
                            invoke str.len
                            if res <u 256 then
                                addr_stack @a0, frame.cfg_base
                                a1 = idx
                                a2 = 256
                                invoke str.copy_z
                            end
                            a2 = 1
                        end
                    end
                    if a2 == 0 then
                        a0 = envp
                        addr.near @a1, _sf_env_home
                        invoke cli.env_get
                        if res ~= 0 then
                            a1 = mem8[res]
                            if a1 ~= 0 then
                                a1 = res
                                addr_stack @a0, frame.cfg_base
                                addr.near @a2, _sf_sub_dot_config
                                a3 = 256
                                invoke str.path_join
                            end
                        end
                    end

                    // 2a. KDE (<cfg_base>/kdeglobals) for monospace ("fixed") or sans-serif ("font")
                    a0 = mem8[stack + frame.cfg_base]
                    a1 = mem64[stack + frame.qkind]
                    if a0 ~= 0 then
                        if a1 <=u 1 then
                            addr_stack @a0, frame.path_buf
                            addr_stack @a1, frame.cfg_base
                            addr.near @a2, _sf_file_kdeglobals
                            movi @a3, 512
                            invoke str.path_join
                            if res ~= 0 then
                                addr_stack @a0, frame.path_buf
                                movi @a1, 262144
                                invoke lfs.mmap_file_ro
                                if res >s 0 then
                                    if res1 >u 0 then
                                        mem64[stack + frame.m_addr] = res
                                        mem64[stack + frame.m_len] = res1
                                        a0 := res
                                        a1 := res1
                                        a3 = mem64[stack + frame.qkind]
                                        if a3 == 0 then
                                            addr.near @a2, _sf_kde_fixed
                                        else
                                            addr.near @a2, _sf_kde_font
                                        end
                                        addr_stack @a3, frame.fam_buf
                                        a4 = 128
                                        invoke sysfont_parse_kdeglobals
                                        idx = res
                                        a0 = mem64[stack + frame.m_addr]
                                        a1 = mem64[stack + frame.m_len]
                                        if_arch x86
                                            sys_trap sys.SYS_MUNMAP
                                        elseif_arch aarch64
                                            sys_trap sys.SYS_MUNMAP
                                        end
                                        if idx == 1 then
                                            a0 = envp
                                            addr_stack @a1, frame.fam_buf
                                            a2 = out_reg
                                            a3 = out_bold
                                            a4 = cap_v
                                            invoke _sysfont_scan_roots
                                            if res == 1 then
                                                a0 = 1
                                                mem64[stack + frame.done] = a0
                                            end
                                        end
                                    end
                                end
                            end
                        end
                    end

                    // 2b. Fontconfig XML: <cfg_base>/fontconfig/fonts.conf
                    a0 = mem64[stack + frame.done]
                    if a0 == 0 then
                        a0 = mem8[stack + frame.cfg_base]
                        if a0 ~= 0 then
                            addr_stack @a0, frame.path_buf
                            addr_stack @a1, frame.cfg_base
                            addr.near @a2, _sf_sub_fc_fonts
                            movi @a3, 512
                            invoke str.path_join
                            if res ~= 0 then
                                addr_stack @a0, frame.path_buf
                                a1 = query
                                a2 = envp
                                a3 = out_reg
                                a4 = out_bold
                                a5 = cap_v
                                invoke _sysfont_try_fc_file
                                if res == 1 then
                                    a0 = 1
                                    mem64[stack + frame.done] = a0
                                end
                            end
                        end
                    end

                    // 2c. /etc/fonts/local.conf
                    a0 = mem64[stack + frame.done]
                    if a0 == 0 then
                        addr.near @a0, _sf_etc_local_conf
                        a1 = query
                        a2 = envp
                        a3 = out_reg
                        a4 = out_bold
                        a5 = cap_v
                        invoke _sysfont_try_fc_file
                        if res == 1 then
                            a0 = 1
                            mem64[stack + frame.done] = a0
                        end
                    end

                    // 2d. /etc/fonts/conf.d
                    a0 = mem64[stack + frame.done]
                    if a0 == 0 then
                        addr.near @a0, _sf_etc_conf_d
                        a1 = query
                        addr_stack @a2, frame.fam_buf
                        a3 = 128
                        invoke sysfont_scan_confd
                        if res == 1 then
                            a0 = envp
                            addr_stack @a1, frame.fam_buf
                            a2 = out_reg
                            a3 = out_bold
                            a4 = cap_v
                            invoke _sysfont_scan_roots
                            if res == 1 then
                                a0 = 1
                                mem64[stack + frame.done] = a0
                            end
                        end
                    end

                    // 2e. /etc/fonts/fonts.conf
                    a0 = mem64[stack + frame.done]
                    if a0 == 0 then
                        addr.near @a0, _sf_etc_fonts_conf
                        a1 = query
                        a2 = envp
                        a3 = out_reg
                        a4 = out_bold
                        a5 = cap_v
                        invoke _sysfont_try_fc_file
                        if res == 1 then
                            a0 = 1
                            mem64[stack + frame.done] = a0
                        end
                    end

                    // 2f. Explicit non-generic family scan
                    a0 = mem64[stack + frame.done]
                    if a0 == 0 then
                        a1 = mem64[stack + frame.qkind]
                        if a1 == 3 then
                            a0 = envp
                            a1 = query
                            a2 = out_reg
                            a3 = out_bold
                            a4 = cap_v
                            invoke _sysfont_scan_roots
                            if res == 1 then
                                a0 = 1
                                mem64[stack + frame.done] = a0
                            end
                        end
                    end
                end

                // ---- Tier 3: Priority fallback families ----
                a0 = mem64[stack + frame.done]
                if a0 == 0 then
                    a1 = mem64[stack + frame.qkind]
                    if a1 == 0 then
                        // monospace fallbacks (10)
                        idx = 0
                        while idx <u 10 do
                            if idx == 0 then
                                addr.near @a1, _sf_fb_m0
                            elseif idx == 1 then
                                addr.near @a1, _sf_fb_m1
                            elseif idx == 2 then
                                addr.near @a1, _sf_fb_m2
                            elseif idx == 3 then
                                addr.near @a1, _sf_fb_m3
                            elseif idx == 4 then
                                addr.near @a1, _sf_fb_m4
                            elseif idx == 5 then
                                addr.near @a1, _sf_fb_m5
                            elseif idx == 6 then
                                addr.near @a1, _sf_fb_m6
                            elseif idx == 7 then
                                addr.near @a1, _sf_fb_m7
                            elseif idx == 8 then
                                addr.near @a1, _sf_fb_m8
                            else
                                addr.near @a1, _sf_fb_m9
                            end
                            a0 = envp
                            a2 = out_reg
                            a3 = out_bold
                            a4 = cap_v
                            invoke _sysfont_scan_roots
                            if res == 1 then
                                a0 = 1
                                mem64[stack + frame.done] = a0
                                break
                            end
                            idx += 1
                        end
                    elseif a1 == 1 then
                        // sans-serif fallbacks (6)
                        idx = 0
                        while idx <u 6 do
                            if idx == 0 then
                                addr.near @a1, _sf_fb_s0
                            elseif idx == 1 then
                                addr.near @a1, _sf_fb_s1
                            elseif idx == 2 then
                                addr.near @a1, _sf_fb_s2
                            elseif idx == 3 then
                                addr.near @a1, _sf_fb_s3
                            elseif idx == 4 then
                                addr.near @a1, _sf_fb_s4
                            else
                                addr.near @a1, _sf_fb_s5
                            end
                            a0 = envp
                            a2 = out_reg
                            a3 = out_bold
                            a4 = cap_v
                            invoke _sysfont_scan_roots
                            if res == 1 then
                                a0 = 1
                                mem64[stack + frame.done] = a0
                                break
                            end
                            idx += 1
                        end
                    elseif a1 == 2 then
                        // serif fallbacks (4)
                        idx = 0
                        while idx <u 4 do
                            if idx == 0 then
                                addr.near @a1, _sf_fb_r0
                            elseif idx == 1 then
                                addr.near @a1, _sf_fb_r1
                            elseif idx == 2 then
                                addr.near @a1, _sf_fb_r2
                            else
                                addr.near @a1, _sf_fb_r3
                            end
                            a0 = envp
                            a2 = out_reg
                            a3 = out_bold
                            a4 = cap_v
                            invoke _sysfont_scan_roots
                            if res == 1 then
                                a0 = 1
                                mem64[stack + frame.done] = a0
                                break
                            end
                            idx += 1
                        end
                    end
                end

                res = mem64[stack + frame.done]
            end
        end
        ret
    end

// ============================================================================
// SFNT Metadata Parser & Cross-Platform Font Enumeration (Linux)
// ============================================================================

// _sysfont_is_font_ext(arg0=path) -> ret0=1 if ends with .ttf, .otf, or .ttc (ci)
_sysfont_is_font_ext:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, res @ abi.ret0
        let p @ abi.s0
        frame save abi.lr, abi.s0, align 16
            p = a0
            addr.near @a1, _sf_ext_ttf
            invoke str.ends_with_ci
            if res == 0 then
                a0 = p
                addr.near @a1, _sf_ext_otf
                invoke str.ends_with_ci
            end
            if res == 0 then
                a0 = p
                addr.near @a1, _sf_ext_ttc
                invoke str.ends_with_ci
            end
        end
        ret
    end

// _sysfont_be16(arg0=ptr) -> ret0=u16 big-endian
_sysfont_be16:
    do
        let p @ abi.arg0, t0 @ abi.t0, res @ abi.ret0
        t0 = mem8[p]
        t0 <<= 8
        res = mem8[p + 1]
        res |= t0
        ret
    end

// _sysfont_be32(arg0=ptr) -> ret0=u32 big-endian
_sysfont_be32:
    do
        let p @ abi.arg0, t0 @ abi.t0, t1 @ abi.t1, res @ abi.ret0
        t0 = mem8[p]
        t0 <<= 24
        t1 = mem8[p + 1]
        t1 <<= 16
        t0 |= t1
        t1 = mem8[p + 2]
        t1 <<= 8
        t0 |= t1
        t1 = mem8[p + 3]
        t0 |= t1
        res = t0
        ret
    end

// _sysfont_parse_post(arg0=buf, arg1=len, arg2=out_meta)
_sysfont_parse_post:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, res @ abi.ret0
        let meta @ abi.s0
        frame save abi.lr, abi.s0, align 16
            if a1 >=u 16 then
                meta = a2
                a0 += 12
                invoke _sysfont_be32
                a1 = res
                a2 = mem32[meta + SysfontMeta.flags]
                a2 |= SYSFONT_FLAG_MONO_KNOWN
                if a1 ~= 0 then
                    a2 |= SYSFONT_FLAG_MONO
                end
                mem32[meta + SysfontMeta.flags] = a2:32
            end
        end
        ret
    end

// _sysfont_parse_os2(arg0=buf, arg1=len, arg2=out_meta)
_sysfont_parse_os2:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, res @ abi.ret0
        let buf @ abi.s0, meta @ abi.s1, flg @ abi.s2
        frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
            if a1 >=u 64 then
                buf = a0
                meta = a2
                flg = mem32[meta + SysfontMeta.flags]

                // usWeightClass at +4 (>= 600 -> Bold)
                a0 = buf
                a0 += 4
                invoke _sysfont_be16
                if res >=u 600 then
                    flg |= SYSFONT_FLAG_BOLD
                end

                // panose[3] (Proportion) at +35 (9 = Monospaced, 2..8 = proportional)
                a1 = mem8[buf + 35]
                if a1 == 9 then
                    flg |= SYSFONT_FLAG_MONO
                    flg |= SYSFONT_FLAG_MONO_KNOWN
                elseif a1 >=u 2 then
                    if a1 <=u 8 then
                        flg |= SYSFONT_FLAG_MONO_KNOWN
                    end
                end

                // fsSelection at +62 (bit 0 = Italic, bit 5 = Bold)
                a0 = buf
                a0 += 62
                invoke _sysfont_be16
                a1 = res
                a2 = a1
                a2 &= 1
                if a2 ~= 0 then
                    flg |= SYSFONT_FLAG_ITALIC
                end
                a2 = a1
                a2 &= 32
                if a2 ~= 0 then
                    flg |= SYSFONT_FLAG_BOLD
                end

                mem32[meta + SysfontMeta.flags] = flg:32
            end
        end
        ret
    end

// _sysfont_parse_name_buf(arg0=buf, arg1=len, arg2=out_meta)
_sysfont_parse_name_buf:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4
        let res @ abi.ret0
        let buf @ abi.s0, nlen @ abi.s1, meta @ abi.s2, idx @ abi.s3, cnt @ abi.s4, stroff @ abi.s5
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, abi.s5, locals(fam_prio: u64, fam_off: u64, fam_len: u64, fam_u16: u64, sub_prio: u64, sub_off: u64, sub_len: u64, sub_u16: u64, cur_rec: u64, plat: u64, enc: u64, lang: u64, nid: u64, slen: u64, soff: u64), align 16
            buf = a0
            nlen = a1
            meta = a2

            a0 = 0
            mem64[stack + frame.fam_prio] = a0
            mem64[stack + frame.fam_off] = a0
            mem64[stack + frame.fam_len] = a0
            mem64[stack + frame.fam_u16] = a0
            mem64[stack + frame.sub_prio] = a0
            mem64[stack + frame.sub_off] = a0
            mem64[stack + frame.sub_len] = a0
            mem64[stack + frame.sub_u16] = a0

            if nlen >=u 6 then
                a0 = buf
                a0 += 2
                invoke _sysfont_be16
                cnt = res

                a0 = buf
                a0 += 4
                invoke _sysfont_be16
                stroff = res

                // recs_end = 6 + cnt * 12
                a1 = cnt
                a1 <<= 3
                a2 = cnt
                a2 <<= 2
                a1 += a2
                a1 += 6

                if stroff <=u nlen then
                    if a1 <=u nlen then
                        idx = 0
                        while idx <u cnt do
                            // cur_rec = buf + 6 + idx * 12
                            a1 = idx
                            a1 <<= 3
                            a2 = idx
                            a2 <<= 2
                            a1 += a2
                            a1 += 6
                            a1 += buf
                            mem64[stack + frame.cur_rec] = a1

                            a0 = a1
                            invoke _sysfont_be16
                            mem64[stack + frame.plat] = res

                            a0 = mem64[stack + frame.cur_rec]
                            a0 += 2
                            invoke _sysfont_be16
                            mem64[stack + frame.enc] = res

                            a0 = mem64[stack + frame.cur_rec]
                            a0 += 4
                            invoke _sysfont_be16
                            mem64[stack + frame.lang] = res

                            a0 = mem64[stack + frame.cur_rec]
                            a0 += 6
                            invoke _sysfont_be16
                            mem64[stack + frame.nid] = res

                            a0 = mem64[stack + frame.cur_rec]
                            a0 += 8
                            invoke _sysfont_be16
                            mem64[stack + frame.slen] = res

                            a0 = mem64[stack + frame.cur_rec]
                            a0 += 10
                            invoke _sysfont_be16
                            mem64[stack + frame.soff] = res

                            a1 = mem64[stack + frame.slen]
                            if a1 >u 0 then
                                a2 = mem64[stack + frame.soff]
                                a2 += stroff
                                a3 = a2
                                a3 += a1
                                if a3 <=u nlen then
                                    // Determine encoding support & priority bonus (a0=bonus, a3=is_u16)
                                    a0 = 0
                                    a3 = 0
                                    a1 = mem64[stack + frame.plat]
                                    if a1 == 3 then
                                        a2 = mem64[stack + frame.enc]
                                        if a2 == 1 then
                                            a3 = 1
                                            a0 = 20
                                        elseif a2 == 10 then
                                            a3 = 1
                                            a0 = 20
                                        end
                                        if a3 == 1 then
                                            a2 = mem64[stack + frame.lang]
                                            if a2 == 0x0409 then
                                                a0 = 30
                                            end
                                        end
                                    elseif a1 == 0 then
                                        a3 = 1
                                        a0 = 15
                                    elseif a1 == 1 then
                                        a2 = mem64[stack + frame.enc]
                                        if a2 == 0 then
                                            a3 = 0
                                            a2 = mem64[stack + frame.lang]
                                            if a2 == 0 then
                                                a0 = 10
                                            else
                                                a0 = 5
                                            end
                                        end
                                    end

                                    if a0 >u 0 then
                                        a1 = mem64[stack + frame.nid]
                                        if a1 == 16 then
                                            a0 += 100
                                            a2 = mem64[stack + frame.fam_prio]
                                            if a0 >u a2 then
                                                mem64[stack + frame.fam_prio] = a0
                                                a2 = mem64[stack + frame.soff]
                                                a2 += stroff
                                                mem64[stack + frame.fam_off] = a2
                                                a2 = mem64[stack + frame.slen]
                                                mem64[stack + frame.fam_len] = a2
                                                mem64[stack + frame.fam_u16] = a3
                                            end
                                        elseif a1 == 1 then
                                            a0 += 50
                                            a2 = mem64[stack + frame.fam_prio]
                                            if a0 >u a2 then
                                                mem64[stack + frame.fam_prio] = a0
                                                a2 = mem64[stack + frame.soff]
                                                a2 += stroff
                                                mem64[stack + frame.fam_off] = a2
                                                a2 = mem64[stack + frame.slen]
                                                mem64[stack + frame.fam_len] = a2
                                                mem64[stack + frame.fam_u16] = a3
                                            end
                                        elseif a1 == 17 then
                                            a0 += 100
                                            a2 = mem64[stack + frame.sub_prio]
                                            if a0 >u a2 then
                                                mem64[stack + frame.sub_prio] = a0
                                                a2 = mem64[stack + frame.soff]
                                                a2 += stroff
                                                mem64[stack + frame.sub_off] = a2
                                                a2 = mem64[stack + frame.slen]
                                                mem64[stack + frame.sub_len] = a2
                                                mem64[stack + frame.sub_u16] = a3
                                            end
                                        elseif a1 == 2 then
                                            a0 += 50
                                            a2 = mem64[stack + frame.sub_prio]
                                            if a0 >u a2 then
                                                mem64[stack + frame.sub_prio] = a0
                                                a2 = mem64[stack + frame.soff]
                                                a2 += stroff
                                                mem64[stack + frame.sub_off] = a2
                                                a2 = mem64[stack + frame.slen]
                                                mem64[stack + frame.sub_len] = a2
                                                mem64[stack + frame.sub_u16] = a3
                                            end
                                        end
                                    end
                                end
                            end
                            idx += 1
                        end

                        // Decode best family name into meta.family[0..127]
                        a0 = mem64[stack + frame.fam_prio]
                        if a0 >u 0 then
                            a1 = mem64[stack + frame.fam_u16]
                            if a1 == 1 then
                                a0 = buf
                                a2 = mem64[stack + frame.fam_off]
                                a0 += a2
                                a1 = mem64[stack + frame.fam_len]
                                a2 = meta
                                a3 = 127
                                invoke uni.utf16be_to_utf8
                                a1 = res
                                a2 = 0
                                mem8[meta + a1] = a2
                            else
                                a0 = buf
                                a2 = mem64[stack + frame.fam_off]
                                a0 += a2
                                a1 = mem64[stack + frame.fam_len]
                                if a1 >u 127 then
                                    a1 = 127
                                end
                                a2 = 0
                                while a2 <u a1 do
                                    a3 = mem8[a0 + a2]
                                    if a3 >=u 128 then
                                        a3 = '?'
                                    end
                                    mem8[meta + a2] = a3
                                    a2 += 1
                                end
                                a3 = 0
                                mem8[meta + a1] = a3
                            end
                        end

                        // Decode best subfamily name into meta.subfamily[0..63]
                        a0 = mem64[stack + frame.sub_prio]
                        if a0 >u 0 then
                            a1 = mem64[stack + frame.sub_u16]
                            if a1 == 1 then
                                a0 = buf
                                a2 = mem64[stack + frame.sub_off]
                                a0 += a2
                                a1 = mem64[stack + frame.sub_len]
                                a2 = meta
                                a2 += SysfontMeta.subfamily
                                a3 = 63
                                invoke uni.utf16be_to_utf8
                                a1 = res
                                a2 = meta
                                a2 += SysfontMeta.subfamily
                                a3 = 0
                                mem8[a2 + a1] = a3
                            else
                                a0 = buf
                                a2 = mem64[stack + frame.sub_off]
                                a0 += a2
                                a1 = mem64[stack + frame.sub_len]
                                if a1 >u 63 then
                                    a1 = 63
                                end
                                a2 = 0
                                while a2 <u a1 do
                                    a3 = mem8[a0 + a2]
                                    if a3 >=u 128 then
                                        a3 = '?'
                                    end
                                    a4 = meta
                                    a4 += SysfontMeta.subfamily
                                    mem8[a4 + a2] = a3
                                    a2 += 1
                                end
                                a4 = meta
                                a4 += SysfontMeta.subfamily
                                a3 = 0
                                mem8[a4 + a1] = a3
                            end

                            // Supplement BOLD / ITALIC flags from subfamily string
                            a0 = meta
                            a0 += SysfontMeta.subfamily
                            addr.near @a1, _sf_tok_bold
                            invoke str.contains_ci
                            if res == 1 then
                                a2 = mem32[meta + SysfontMeta.flags]
                                a2 |= SYSFONT_FLAG_BOLD
                                mem32[meta + SysfontMeta.flags] = a2:32
                            end
                            a0 = meta
                            a0 += SysfontMeta.subfamily
                            addr.near @a1, _sf_tok_italic
                            invoke str.contains_ci
                            if res == 0 then
                                a0 = meta
                                a0 += SysfontMeta.subfamily
                                addr.near @a1, _sf_tok_oblique
                                invoke str.contains_ci
                            end
                            if res == 1 then
                                a2 = mem32[meta + SysfontMeta.flags]
                                a2 |= SYSFONT_FLAG_ITALIC
                                mem32[meta + SysfontMeta.flags] = a2:32
                            end
                        end
                    end
                end
            end
        end
        ret
    end

// sysfont_parse_sfnt(arg0=buf, arg1=buf_len, arg2=out_meta) -> ret0=1 on valid SFNT/TTC, 0 on invalid/truncated
sysfont_parse_sfnt:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
        let res @ abi.ret0
        let buf @ abi.s0, blen @ abi.s1, meta @ abi.s2, sfnt_base @ abi.s3, ntbl @ abi.s4, idx @ abi.s5
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, abi.s5, locals(ttc_cnt: u64, name_off: u64, name_len: u64, cur_rec: u64, cur_tag: u64, cur_off: u64, cur_len: u64, ok_v: u64), align 16
            buf = a0
            blen = a1
            meta = a2
            a0 = 0
            mem64[stack + frame.ok_v] = a0
            mem64[stack + frame.name_off] = a0
            mem64[stack + frame.name_len] = a0

            if buf ~= 0 then
                if meta ~= 0 then
                    // Zero out_meta fields
                    mem8[meta + SysfontMeta.family] = a0
                    mem8[meta + SysfontMeta.subfamily] = a0
                    mem32[meta + SysfontMeta.flags] = a0:32
                    mem32[meta + SysfontMeta.ttc_count] = a0:32

                    if blen >=u 12 then
                        a0 = buf
                        invoke _sysfont_be32
                        a1 = res

                        sfnt_base = 0
                        a2 = 1
                        mem64[stack + frame.ttc_cnt] = a2
                        a3 = 1

                        // Check for TrueType Collection ('ttcf' = 0x74746366)
                        movi @a2, 0x74746366
                        if a1 == a2 then
                            a3 = 0
                            if blen >=u 16 then
                                a0 = buf
                                a0 += 8
                                invoke _sysfont_be32
                                a2 = res
                                if a2 >u 0 then
                                    mem64[stack + frame.ttc_cnt] = a2
                                    a0 = buf
                                    a0 += 12
                                    invoke _sysfont_be32
                                    sfnt_base = res
                                    a2 = sfnt_base
                                    a2 += 12
                                    if a2 <=u blen then
                                        a0 = buf
                                        a0 += sfnt_base
                                        invoke _sysfont_be32
                                        a1 = res
                                        a3 = 1
                                    end
                                end
                            end
                        end

                        if a3 == 1 then
                            // Validate SFNT scaler type: 0x00010000, 'OTTO' (0x4F54544F), 'true' (0x74727565)
                            a3 = 0
                            movi @a2, 0x00010000
                            if a1 == a2 then
                                a3 = 1
                            else
                                movi @a2, 0x4F54544F
                                if a1 == a2 then
                                    a3 = 1
                                else
                                    movi @a2, 0x74727565
                                    if a1 == a2 then
                                        a3 = 1
                                    end
                                end
                            end

                            if a3 == 1 then
                                a0 = buf
                                a0 += sfnt_base
                                a0 += 4
                                invoke _sysfont_be16
                                ntbl = res

                                // dir_end = sfnt_base + 12 + ntbl * 16
                                a1 = ntbl
                                a1 <<= 4
                                a1 += sfnt_base
                                a1 += 12
                                if a1 <=u blen then
                                    a2 = mem64[stack + frame.ttc_cnt]
                                    mem32[meta + SysfontMeta.ttc_count] = a2:32

                                    idx = 0
                                    while idx <u ntbl do
                                        a1 = idx
                                        a1 <<= 4
                                        a1 += sfnt_base
                                        a1 += 12
                                        a1 += buf
                                        mem64[stack + frame.cur_rec] = a1

                                        a0 = a1
                                        invoke _sysfont_be32
                                        mem64[stack + frame.cur_tag] = res

                                        a0 = mem64[stack + frame.cur_rec]
                                        a0 += 8
                                        invoke _sysfont_be32
                                        mem64[stack + frame.cur_off] = res

                                        a0 = mem64[stack + frame.cur_rec]
                                        a0 += 12
                                        invoke _sysfont_be32
                                        mem64[stack + frame.cur_len] = res

                                        // Bounds-check table: off + len <= blen (64-bit, no u32 overflow)
                                        a1 = mem64[stack + frame.cur_off]
                                        a2 = mem64[stack + frame.cur_len]
                                        a3 = a1
                                        a3 += a2
                                        if a3 <=u blen then
                                            a0 = mem64[stack + frame.cur_tag]
                                            movi @a3, 0x706F7374   // 'post'
                                            if a0 == a3 then
                                                a0 = buf
                                                a0 += a1
                                                a1 = a2
                                                a2 = meta
                                                invoke _sysfont_parse_post
                                            else
                                                movi @a3, 0x4F532F32   // 'OS/2'
                                                if a0 == a3 then
                                                    a0 = buf
                                                    a0 += a1
                                                    a1 = a2
                                                    a2 = meta
                                                    invoke _sysfont_parse_os2
                                                else
                                                    movi @a3, 0x6E616D65   // 'name'
                                                    if a0 == a3 then
                                                        mem64[stack + frame.name_off] = a1
                                                        mem64[stack + frame.name_len] = a2
                                                    end
                                                end
                                            end
                                        end
                                        idx += 1
                                    end

                                    // Parse 'name' table after post/OS2
                                    a1 = mem64[stack + frame.name_len]
                                    if a1 >=u 6 then
                                        a0 = buf
                                        a2 = mem64[stack + frame.name_off]
                                        a0 += a2
                                        a2 = meta
                                        invoke _sysfont_parse_name_buf
                                    end

                                    a0 = 1
                                    mem64[stack + frame.ok_v] = a0
                                end
                            end
                        end
                    end
                end
            end
            res = mem64[stack + frame.ok_v]
        end
        ret
    end

// _sysfont_read_file_meta(arg0=path, arg1=out_meta) -> ret0=1 on valid SFNT/TTC, 0 on failure
// Uses pread64 on header + exact post/OS2/name table ranges so arbitrarily large CJK fonts work with tiny stack.
_sysfont_read_file_meta:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
        let res @ abi.ret0
        let fd @ abi.s0, meta @ abi.s1, fsz @ abi.s2, nread @ abi.s3, sfnt_rel @ abi.s4, idx @ abi.s5
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, abi.s5, locals(st: sys.LinuxStat, hdr: u8[3584], ttc_cnt: u64, ntbl: u64, post_off: u64, post_len: u64, os2_off: u64, os2_len: u64, name_off: u64, name_len: u64, cur_rec: u64, cur_tag: u64, cur_off: u64, ok_v: u64), align 16
            meta = a1
            a2 = 0
            mem64[stack + frame.ok_v] = a2
            mem64[stack + frame.post_off] = a2
            mem64[stack + frame.post_len] = a2
            mem64[stack + frame.os2_off] = a2
            mem64[stack + frame.os2_len] = a2
            mem64[stack + frame.name_off] = a2
            mem64[stack + frame.name_len] = a2

            if a0 ~= 0 then
                if meta ~= 0 then
                    mem8[meta + SysfontMeta.family] = a2
                    mem8[meta + SysfontMeta.subfamily] = a2
                    mem32[meta + SysfontMeta.flags] = a2:32
                    mem32[meta + SysfontMeta.ttc_count] = a2:32

                    // openat(AT_FDCWD, path, O_RDONLY | O_NONBLOCK | O_CLOEXEC, 0)
                    a1 = a0
                    a0 = sys.AT_FDCWD
                    movi @a2, sys.O_RDONLY | sys.O_NONBLOCK | sys.O_CLOEXEC
                    if_arch x86
                        xor r10d, r10d
                        sys_trap sys.SYS_OPENAT
                    elseif_arch aarch64
                        mov @a3, 0
                        sys_trap sys.SYS_OPENAT
                    end
                    if res >=s 0 then
                        fd = res
                        a0 = fd
                        addr_stack @a1, frame.st
                        if_arch x86
                            sys_trap sys.SYS_FSTAT
                        elseif_arch aarch64
                            sys_trap sys.SYS_FSTAT
                        end
                        if res >=s 0 then
                            a0 = mem32[stack + frame.st + sys.LinuxStat.st_mode]
                            movi @a1, sys.S_IFMT
                            a0 &= a1
                            movi @a1, sys.S_IFREG
                            if a0 == a1 then
                                fsz = mem64[stack + frame.st + sys.LinuxStat.st_size]
                                if fsz >=u 12 then
                                    // Read first min(fsz, 2048) bytes
                                    a2 = fsz
                                    movi @a3, 2048
                                    if a2 >u a3 then
                                        a2 = a3
                                    end
                                    a0 = fd
                                    addr_stack @a1, frame.hdr
                                    a3 = 0
                                    invoke lfs.pread64
                                    if res >=s 12 then
                                        nread = res
                                        addr_stack @a0, frame.hdr
                                        invoke _sysfont_be32
                                        a1 = res

                                        sfnt_rel = 0
                                        a2 = 1
                                        mem64[stack + frame.ttc_cnt] = a2
                                        a3 = 1

                                        // Handle TTC ('ttcf')
                                        movi @a2, 0x74746366
                                        if a1 == a2 then
                                            a3 = 0
                                            if nread >=u 16 then
                                                addr_stack @a0, frame.hdr
                                                a0 += 8
                                                invoke _sysfont_be32
                                                a2 = res
                                                if a2 >u 0 then
                                                    mem64[stack + frame.ttc_cnt] = a2
                                                    addr_stack @a0, frame.hdr
                                                    a0 += 12
                                                    invoke _sysfont_be32
                                                    a2 = res
                                                    // Check face0_off + 12 <= fsz
                                                    a0 = a2
                                                    a0 += 12
                                                    if a0 <=u fsz then
                                                        if a0 <=u nread then
                                                            sfnt_rel = a2
                                                            addr_stack @a0, frame.hdr
                                                            a0 += sfnt_rel
                                                            invoke _sysfont_be32
                                                            a1 = res
                                                            a3 = 1
                                                        else
                                                            // pread 2048 bytes starting at face0_off
                                                            a0 = fd
                                                            addr_stack @a1, frame.hdr
                                                            a3 = a2
                                                            movi @a2, 2048
                                                            invoke lfs.pread64
                                                            if res >=s 12 then
                                                                nread = res
                                                                sfnt_rel = 0
                                                                addr_stack @a0, frame.hdr
                                                                invoke _sysfont_be32
                                                                a1 = res
                                                                a3 = 1
                                                            end
                                                        end
                                                    end
                                                end
                                            end
                                        end

                                        if a3 == 1 then
                                            // Validate SFNT scaler type
                                            a3 = 0
                                            movi @a2, 0x00010000
                                            if a1 == a2 then
                                                a3 = 1
                                            else
                                                movi @a2, 0x4F54544F
                                                if a1 == a2 then
                                                    a3 = 1
                                                else
                                                    movi @a2, 0x74727565
                                                    if a1 == a2 then
                                                        a3 = 1
                                                    end
                                                end
                                            end

                                            if a3 == 1 then
                                                addr_stack @a0, frame.hdr
                                                a0 += sfnt_rel
                                                a0 += 4
                                                invoke _sysfont_be16
                                                a1 = res
                                                // Clamp ntbl to records present in hdr[sfnt_rel+12 .. nread]
                                                a2 = nread
                                                a2 -= sfnt_rel
                                                a2 -= 12
                                                a2 >>= 4
                                                if a1 >u a2 then
                                                    a1 = a2
                                                end
                                                mem64[stack + frame.ntbl] = a1

                                                a2 = mem64[stack + frame.ttc_cnt]
                                                mem32[meta + SysfontMeta.ttc_count] = a2:32

                                                idx = 0
                                                a2 = mem64[stack + frame.ntbl]
                                                while idx <u a2 do
                                                    addr_stack @a1, frame.hdr
                                                    a1 += sfnt_rel
                                                    a1 += 12
                                                    a3 = idx
                                                    a3 <<= 4
                                                    a1 += a3
                                                    mem64[stack + frame.cur_rec] = a1

                                                    a0 = a1
                                                    invoke _sysfont_be32
                                                    mem64[stack + frame.cur_tag] = res

                                                    a0 = mem64[stack + frame.cur_rec]
                                                    a0 += 8
                                                    invoke _sysfont_be32
                                                    mem64[stack + frame.cur_off] = res

                                                    a0 = mem64[stack + frame.cur_rec]
                                                    a0 += 12
                                                    invoke _sysfont_be32
                                                    a2 = res

                                                    a1 = mem64[stack + frame.cur_off]
                                                    a3 = a1
                                                    a3 += a2
                                                    if a3 <=u fsz then
                                                        a0 = mem64[stack + frame.cur_tag]
                                                        movi @a3, 0x706F7374
                                                        if a0 == a3 then
                                                            mem64[stack + frame.post_off] = a1
                                                            mem64[stack + frame.post_len] = a2
                                                        else
                                                            movi @a3, 0x4F532F32
                                                            if a0 == a3 then
                                                                mem64[stack + frame.os2_off] = a1
                                                                mem64[stack + frame.os2_len] = a2
                                                            else
                                                                movi @a3, 0x6E616D65
                                                                if a0 == a3 then
                                                                    mem64[stack + frame.name_off] = a1
                                                                    mem64[stack + frame.name_len] = a2
                                                                end
                                                            end
                                                        end
                                                    end
                                                    idx += 1
                                                    a2 = mem64[stack + frame.ntbl]
                                                end

                                                // Read & parse 'post' (16 bytes needed)
                                                a1 = mem64[stack + frame.post_len]
                                                if a1 >=u 16 then
                                                    a0 = fd
                                                    addr_stack @a1, frame.hdr
                                                    a2 = 16
                                                    a3 = mem64[stack + frame.post_off]
                                                    invoke lfs.pread64
                                                    if res >=s 16 then
                                                        a1 = res
                                                        addr_stack @a0, frame.hdr
                                                        a2 = meta
                                                        invoke _sysfont_parse_post
                                                    end
                                                end

                                                // Read & parse 'OS/2' (64 bytes needed)
                                                a1 = mem64[stack + frame.os2_len]
                                                if a1 >=u 64 then
                                                    a0 = fd
                                                    addr_stack @a1, frame.hdr
                                                    a2 = 64
                                                    a3 = mem64[stack + frame.os2_off]
                                                    invoke lfs.pread64
                                                    if res >=s 64 then
                                                        a1 = res
                                                        addr_stack @a0, frame.hdr
                                                        a2 = meta
                                                        invoke _sysfont_parse_os2
                                                    end
                                                end

                                                // Read & parse 'name' (up to 3584 bytes)
                                                a2 = mem64[stack + frame.name_len]
                                                if a2 >=u 6 then
                                                    movi @a3, 3584
                                                    if a2 >u a3 then
                                                        a2 = a3
                                                    end
                                                    a0 = fd
                                                    addr_stack @a1, frame.hdr
                                                    a3 = mem64[stack + frame.name_off]
                                                    invoke lfs.pread64
                                                    if res >=s 6 then
                                                        a1 = res
                                                        addr_stack @a0, frame.hdr
                                                        a2 = meta
                                                        invoke _sysfont_parse_name_buf
                                                    end
                                                end

                                                a0 = 1
                                                mem64[stack + frame.ok_v] = a0
                                            end
                                        end
                                    end
                                end
                            end
                        end
                        a0 = fd
                        if_arch x86
                            sys_trap sys.SYS_CLOSE
                        elseif_arch aarch64
                            sys_trap sys.SYS_CLOSE
                        end
                    end
                end
            end
            res = mem64[stack + frame.ok_v]
        end
        ret
    end

// _sysfont_fallback_stem(arg0=basename, arg1=out_fam, arg2=cap)
// Copies basename without extension (and strips trailing -Regular/-Bold/-Italic if present).
_sysfont_fallback_stem:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
        let base @ abi.s0, dst @ abi.s1, cap @ abi.s2
        frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
            base = a0
            dst = a1
            cap = a2
            if cap >u 0 then
                // Find last '.' or end
                a0 = 0
                a1 = 0
                a2 = mem8[base]
                while a2 ~= 0 do
                    if a2 == '.' then
                        a1 = a0
                    end
                    a0 += 1
                    a2 = mem8[base + a0]
                end
                if a1 == 0 then
                    a1 = a0
                end
                // Also stop at first '-' if prefix is non-empty (e.g. "MyFont-Regular.ttf" -> "MyFont")
                a0 = 0
                while a0 <u a1 do
                    a2 = mem8[base + a0]
                    if a2 == '-' then
                        if a0 >u 0 then
                            a1 = a0
                        end
                        break
                    end
                    a0 += 1
                end
                a3 = cap
                a3 -= 1
                if a1 >u a3 then
                    a1 = a3
                end
                a0 = 0
                while a0 <u a1 do
                    a2 = mem8[base + a0]
                    mem8[dst + a0] = a2
                    a0 += 1
                end
                a2 = 0
                mem8[dst + a1] = a2
            end
        end
        ret
    end

// _sysfont_enum_dir(arg0=dir_path, arg1=filter_flags, arg2=out_entries, arg3=max_entries, arg4=cur_count) -> ret0=new_count
_sysfont_enum_dir:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4
        let res @ abi.ret0, res1 @ abi.ret1
        let flt @ abi.s0, entries @ abi.s1, max_e @ abi.s2, cnt @ abi.s3, cur_path @ abi.s4, cur_base @ abi.s5
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, abi.s5, locals(scratch: u8[3584], walker: lfs.DirWalker, ent: lfs.DirWalkEntry, meta: SysfontMeta, is_mono: u64, is_bold: u64, idx_v: u64), align 16
            flt = a1
            entries = a2
            max_e = a3
            cnt = a4

            if a0 ~= 0 then
                a1 = a0
                addr_stack @a0, frame.walker
                addr_stack @a2, frame.scratch
                movi @a3, 3584
                a4 = 6
                invoke lfs.dir_walk_init
                if res == 0 then
                    repeat
                        addr_stack @a0, frame.walker
                        addr_stack @a1, frame.ent
                        invoke lfs.dir_walk_next
                        if res <=s 0 then
                            break
                        end

                        a0 = mem8[stack + frame.ent + lfs.DirWalkEntry.d_type]
                        if a0 ~= sys.DT_DIR then
                            a1 = mem64[stack + frame.ent + lfs.DirWalkEntry.path_ptr]
                            a2 = mem32[stack + frame.ent + lfs.DirWalkEntry.path_len]
                            if a2 <u 256 then
                                cur_path = a1
                                a0 = cur_path
                                invoke _sysfont_is_font_ext
                                if res == 1 then
                                    // Extract basename
                                    a0 = cur_path
                                    cur_base = cur_path
                                    a2 = mem8[a0]
                                    while a2 ~= 0 do
                                        if a2 == '/' then
                                            cur_base = a0
                                            cur_base += 1
                                        end
                                        a0 += 1
                                        a2 = mem8[a0]
                                    end

                                    // Read SFNT metadata via pread64
                                    a0 = cur_path
                                    addr_stack @a1, frame.meta
                                    invoke _sysfont_read_file_meta
                                    if res == 1 then
                                        // Fallback family name if SFNT name table lacked one
                                        a0 = mem8[stack + frame.meta + SysfontMeta.family]
                                        if a0 == 0 then
                                            a0 = cur_base
                                            addr_stack @a1, frame.meta
                                            a2 = 128
                                            invoke _sysfont_fallback_stem
                                        end

                                        // Determine monospace flag
                                        a0 = mem32[stack + frame.meta + SysfontMeta.flags]
                                        a1 = a0
                                        a1 &= SYSFONT_FLAG_MONO_KNOWN
                                        if a1 ~= 0 then
                                            a1 = a0
                                            a1 &= SYSFONT_FLAG_MONO
                                            if a1 ~= 0 then
                                                a2 = 1
                                            else
                                                a2 = 0
                                            end
                                            mem64[stack + frame.is_mono] = a2
                                        else
                                            // Heuristic fallback if neither post nor OS/2 specified
                                            addr_stack @a0, frame.meta
                                            addr.near @a1, _sf_tok_mono
                                            invoke str.contains_ci
                                            mem64[stack + frame.is_mono] = res
                                        end

                                        // Apply filter_flags
                                        a3 = 1
                                        a2 = mem64[stack + frame.is_mono]
                                        if flt == SYSFONT_FILTER_MONO then
                                            if a2 == 0 then
                                                a3 = 0
                                            end
                                        elseif flt == SYSFONT_FILTER_PROP then
                                            if a2 ~= 0 then
                                                a3 = 0
                                            end
                                        end

                                        if a3 == 1 then
                                            // Determine bold vs regular
                                            a0 = mem32[stack + frame.meta + SysfontMeta.flags]
                                            a0 &= SYSFONT_FLAG_BOLD
                                            if a0 ~= 0 then
                                                a1 = 1
                                                mem64[stack + frame.is_bold] = a1
                                            else
                                                a0 = cur_base
                                                invoke _sysfont_score_face
                                                if res1 >u 0 then
                                                    a1 = 1
                                                else
                                                    a1 = 0
                                                end
                                                mem64[stack + frame.is_bold] = a1
                                            end

                                            // Search existing entries for matching family (case-insensitive)
                                            a0 = 0
                                            mem64[stack + frame.idx_v] = a0
                                            a3 = 0
                                            while a0 <u cnt do
                                                // slot_ptr = entries + idx * SysfontEntry.SIZE (648)
                                                a1 = a0
                                                movi @a2, SysfontEntry.SIZE
                                                a1 *= a2
                                                a1 += entries
                                                a0 = a1
                                                addr_stack @a1, frame.meta
                                                invoke str.eq_ci
                                                if res == 1 then
                                                    a3 = 1
                                                    break
                                                end
                                                a0 = mem64[stack + frame.idx_v]
                                                a0 += 1
                                                mem64[stack + frame.idx_v] = a0
                                            end

                                            if a3 == 1 then
                                                // Merge into existing entry
                                                a0 = mem64[stack + frame.idx_v]
                                                movi @a2, SysfontEntry.SIZE
                                                a0 *= a2
                                                a0 += entries
                                                // a0 = slot_ptr
                                                a1 = mem64[stack + frame.is_bold]
                                                a2 = mem32[a0 + SysfontEntry.flags]
                                                if a1 == 0 then
                                                    a3 = a2
                                                    a3 &= SYSFONT_FLAG_HAS_REG
                                                    if a3 == 0 then
                                                        a2 |= SYSFONT_FLAG_HAS_REG
                                                        mem32[a0 + SysfontEntry.flags] = a2:32
                                                        a0 += SysfontEntry.reg_path
                                                        a1 = cur_path
                                                        a2 = 256
                                                        invoke str.copy_z
                                                    end
                                                else
                                                    a3 = a2
                                                    a3 &= SYSFONT_FLAG_HAS_BOLD
                                                    if a3 == 0 then
                                                        a2 |= SYSFONT_FLAG_HAS_BOLD
                                                        mem32[a0 + SysfontEntry.flags] = a2:32
                                                        a0 += SysfontEntry.bold_path
                                                        a1 = cur_path
                                                        a2 = 256
                                                        invoke str.copy_z
                                                    end
                                                end
                                            elseif cnt <u max_e then
                                                // Append new entry at entries[cnt]
                                                a0 = cnt
                                                movi @a2, SysfontEntry.SIZE
                                                a0 *= a2
                                                a0 += entries
                                                mem64[stack + frame.idx_v] = a0

                                                a1 = 0
                                                mem8[a0 + SysfontEntry.family] = a1
                                                mem8[a0 + SysfontEntry.reg_path] = a1
                                                mem8[a0 + SysfontEntry.bold_path] = a1
                                                mem32[a0 + SysfontEntry.ttc_index] = a1:32

                                                a2 = mem32[stack + frame.meta + SysfontMeta.flags]
                                                movi @a3, SYSFONT_FLAG_MONO | SYSFONT_FLAG_MONO_KNOWN
                                                a2 &= a3
                                                a3 = mem64[stack + frame.is_mono]
                                                if a3 ~= 0 then
                                                    a2 |= SYSFONT_FLAG_MONO
                                                end
                                                a3 = mem64[stack + frame.is_bold]
                                                if a3 == 0 then
                                                    a2 |= SYSFONT_FLAG_HAS_REG
                                                else
                                                    a2 |= SYSFONT_FLAG_HAS_BOLD
                                                end
                                                mem32[a0 + SysfontEntry.flags] = a2:32

                                                // Copy family
                                                addr_stack @a1, frame.meta
                                                a2 = 128
                                                invoke str.copy_z

                                                // Copy reg_path or bold_path
                                                a0 = mem64[stack + frame.idx_v]
                                                a3 = mem64[stack + frame.is_bold]
                                                if a3 == 0 then
                                                    a0 += SysfontEntry.reg_path
                                                else
                                                    a0 += SysfontEntry.bold_path
                                                end
                                                a1 = cur_path
                                                a2 = 256
                                                invoke str.copy_z

                                                cnt += 1
                                            end
                                        end
                                    end
                                end
                            end
                        end
                    until flt <s 0

                    addr_stack @a0, frame.walker
                    invoke lfs.dir_walk_close
                end
            end
            res = cnt
        end
        ret
    end

// sysfont_enumerate(arg0=filter_flags, arg1=envp_or_null, arg2=out_entries, arg3=max_entries) -> ret0=count
sysfont_enumerate:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4
        let res @ abi.ret0
        let flt @ abi.s0, envp @ abi.s1, entries @ abi.s2, max_e @ abi.s3, cnt @ abi.s4, idx @ abi.s5
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, abi.s5, locals(dir_buf: u8[512]), align 16
            flt = a0
            envp = a1
            entries = a2
            max_e = a3
            cnt = 0

            if entries ~= 0 then
                if max_e >u 0 then
                    idx = 0
                    while idx <u 5 do
                        a0 = 0
                        if idx == 0 then
                            // $XDG_DATA_HOME/fonts
                            if envp ~= 0 then
                                a0 = envp
                                addr.near @a1, _sf_env_xdg_data
                                invoke cli.env_get
                                if res ~= 0 then
                                    a1 = mem8[res]
                                    if a1 ~= 0 then
                                        a1 = res
                                        addr_stack @a0, frame.dir_buf
                                        addr.near @a2, _sf_sub_fonts
                                        movi @a3, 512
                                        invoke str.path_join
                                        if res ~= 0 then
                                            addr_stack @a0, frame.dir_buf
                                        else
                                            a0 = 0
                                        end
                                    else
                                        a0 = 0
                                    end
                                else
                                    a0 = 0
                                end
                            end
                        elseif idx == 1 then
                            // $HOME/.local/share/fonts
                            if envp ~= 0 then
                                a0 = envp
                                addr.near @a1, _sf_env_home
                                invoke cli.env_get
                                if res ~= 0 then
                                    a1 = mem8[res]
                                    if a1 ~= 0 then
                                        a1 = res
                                        addr_stack @a0, frame.dir_buf
                                        addr.near @a2, _sf_sub_local_fonts
                                        movi @a3, 512
                                        invoke str.path_join
                                        if res ~= 0 then
                                            addr_stack @a0, frame.dir_buf
                                        else
                                            a0 = 0
                                        end
                                    else
                                        a0 = 0
                                    end
                                else
                                    a0 = 0
                                end
                            end
                        elseif idx == 2 then
                            // $HOME/.fonts
                            if envp ~= 0 then
                                a0 = envp
                                addr.near @a1, _sf_env_home
                                invoke cli.env_get
                                if res ~= 0 then
                                    a1 = mem8[res]
                                    if a1 ~= 0 then
                                        a1 = res
                                        addr_stack @a0, frame.dir_buf
                                        addr.near @a2, _sf_sub_dot_fonts
                                        movi @a3, 512
                                        invoke str.path_join
                                        if res ~= 0 then
                                            addr_stack @a0, frame.dir_buf
                                        else
                                            a0 = 0
                                        end
                                    else
                                        a0 = 0
                                    end
                                else
                                    a0 = 0
                                end
                            end
                        elseif idx == 3 then
                            addr.near @a0, _sf_root_usr_local
                        else
                            addr.near @a0, _sf_root_usr_share
                        end

                        if a0 ~= 0 then
                            a1 = flt
                            a2 = entries
                            a3 = max_e
                            a4 = cnt
                            invoke _sysfont_enum_dir
                            cnt = res
                        end
                        idx += 1
                    end
                end
            end
            res = cnt
        end
        ret
    end

// ---- Immutable String Literals (in text region, PC-relative via addr.near) ----
_sf_ext_ttf:         byte ".ttf", 0
_sf_ext_otf:         byte ".otf", 0
_sf_ext_ttc:         byte ".ttc", 0
_sf_ext_conf:        byte ".conf", 0

_sf_arg_f:           byte "-f", 0
_sf_arg_fmt:         byte "%{file}", 10, 0
_sf_arg_dd:          byte "--", 0

_sf_sec_general:     byte "General", 0
_sf_kde_fixed:       byte "fixed", 0
_sf_kde_font:        byte "font", 0

_sf_tag_alias:       byte "alias", 0
_sf_tag_prefer:      byte "prefer", 0
_sf_tag_family:      byte "family", 0

_sf_tok_bold:        byte "bold", 0
_sf_tok_dash_bd:     byte "-bd", 0
_sf_tok_bd_dot:      byte "bd.", 0
_sf_tok_italic:      byte "italic", 0
_sf_tok_oblique:     byte "oblique", 0
_sf_tok_regular:     byte "regular", 0
_sf_tok_book:        byte "book", 0
_sf_tok_medium:      byte "medium", 0
_sf_tok_light:       byte "light", 0
_sf_tok_thin:        byte "thin", 0
_sf_tok_condensed:   byte "condensed", 0
_sf_tok_semibold:    byte "semibold", 0
_sf_tok_extrabold:   byte "extrabold", 0
_sf_tok_demibold:    byte "demibold", 0
_sf_tok_ultrabold:   byte "ultrabold", 0
_sf_tok_mono:        byte "mono", 0

_sf_env_no_fc:       byte "SYSFONT_NO_FCMATCH", 0
_sf_str_1:           byte "1", 0
_sf_env_xdg_cfg:     byte "XDG_CONFIG_HOME", 0
_sf_env_xdg_data:    byte "XDG_DATA_HOME", 0
_sf_env_home:        byte "HOME", 0

_sf_q_mono:          byte "monospace", 0
_sf_q_sans:          byte "sans-serif", 0
_sf_q_serif:         byte "serif", 0

_sf_fc_exe0:         byte "/usr/bin/fc-match", 0
_sf_fc_exe1:         byte "/bin/fc-match", 0
_sf_fc_exe2:         byte "/usr/local/bin/fc-match", 0
_sf_fc_exe3:         byte "/run/current-system/sw/bin/fc-match", 0

_sf_sub_fonts:       byte "fonts", 0
_sf_sub_local_fonts: byte ".local/share/fonts", 0
_sf_sub_dot_fonts:   byte ".fonts", 0
_sf_sub_dot_config:  byte ".config", 0
_sf_file_kdeglobals: byte "kdeglobals", 0
_sf_sub_fc_fonts:    byte "fontconfig/fonts.conf", 0

_sf_root_usr_local:  byte "/usr/local/share/fonts", 0
_sf_root_usr_share:  byte "/usr/share/fonts", 0
_sf_etc_local_conf:  byte "/etc/fonts/local.conf", 0
_sf_etc_conf_d:      byte "/etc/fonts/conf.d", 0
_sf_etc_fonts_conf:  byte "/etc/fonts/fonts.conf", 0

// Tier 3 monospace fallbacks
_sf_fb_m0:           byte "JetBrains Mono", 0
_sf_fb_m1:           byte "Fira Code", 0
_sf_fb_m2:           byte "Cascadia", 0
_sf_fb_m3:           byte "Hack", 0
_sf_fb_m4:           byte "DejaVu Sans Mono", 0
_sf_fb_m5:           byte "Liberation Mono", 0
_sf_fb_m6:           byte "Noto Sans Mono", 0
_sf_fb_m7:           byte "Ubuntu Mono", 0
_sf_fb_m8:           byte "Droid Sans Mono", 0
_sf_fb_m9:           byte "FreeMono", 0

// Tier 3 sans-serif fallbacks
_sf_fb_s0:           byte "Noto Sans", 0
_sf_fb_s1:           byte "DejaVu Sans", 0
_sf_fb_s2:           byte "Liberation Sans", 0
_sf_fb_s3:           byte "Ubuntu", 0
_sf_fb_s4:           byte "Cantarell", 0
_sf_fb_s5:           byte "FreeSans", 0

// Tier 3 serif fallbacks
_sf_fb_r0:           byte "Noto Serif", 0
_sf_fb_r1:           byte "DejaVu Serif", 0
_sf_fb_r2:           byte "Liberation Serif", 0
_sf_fb_r3:           byte "FreeSerif", 0

end // end if_abi win64 ... else (Linux)

align 4
end // end region text

end // end if_abi none ... else
