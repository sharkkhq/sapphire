#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
KY="$ROOT/sapphire"
if [ "$(uname -m)" = "x86_64" ] || [ "$(uname -m)" = "amd64" ]; then
    RUN_X64=""
    RUN_A64="$(command -v qemu-aarch64 || echo /usr/bin/qemu-aarch64)"
else
    RUN_A64=""
    RUN_X64="$(command -v qemu-x86_64 || echo /usr/local/bin/qemu-x86_64)"
fi

TMP="$(mktemp -d "${TMPDIR:-/tmp}/test_std_sysfont.XXXXXX")"
trap 'rm -rf "$TMP"' EXIT

echo "=== 1. Import-Only 0-Byte Guarantee (All 6 ABIs) ==="
cat > "$TMP/import_only.asm" <<'EOF'
import "std/os/sysfont.asm" as sf
EOF

for target in sysv_x64 aapcs64 win64_x64 win64_a64 darwin_x64 darwin_a64; do
    "$KY" build --target "$target" "$TMP/import_only.asm" -o "$TMP/imp_${target}.bin"
    sz=$(wc -c < "$TMP/imp_${target}.bin")
    if [ "$sz" -ne 0 ]; then
        echo "FAIL: import-only emitted $sz bytes on $target (expected 0)"
        exit 1
    fi
done
echo "PASS: Import-only emits 0 bytes on sysv_x64, aapcs64, win64_x64, win64_a64, darwin_x64, and darwin_a64."

echo "=== 1b. 6-ABI Standalone Proof (--check-unemitted --std-pin --pin-safe --lint --fmt) ==="
set +e
ALL6_SF_OUT=$("$KY" check --target sysv_x64,aapcs64,win64_x64,win64_a64,darwin_x64,darwin_a64 \
    --check-unemitted --std-pin --pin-safe --lint --fmt std/os/sysfont.asm 2>&1)
ALL6_SF_RC=$?
set -e
if [ "$ALL6_SF_RC" -ne 0 ]; then
    printf '%s\n' "$ALL6_SF_OUT"
    echo "FAIL: 6-ABI standalone check exited with status $ALL6_SF_RC"
    exit 1
fi
if printf '%s\n' "$ALL6_SF_OUT" | grep -qE '^\[(VIOLATED|UNPROVEN)'; then
    printf '%s\n' "$ALL6_SF_OUT"
    echo "FAIL: 6-ABI standalone check had VIOLATED or UNPROVEN entries"
    exit 1
fi
ALL6_SF_CLEAN=$(printf '%s\n' "$ALL6_SF_OUT" | grep -c '0 violated, 0 unproven, 0 findings' || true)
if [ "$ALL6_SF_CLEAN" -ne 6 ]; then
    printf '%s\n' "$ALL6_SF_OUT"
    echo "FAIL: expected 0 violated/0 unproven/0 findings on all 6 ABIs (got $ALL6_SF_CLEAN)"
    exit 1
fi
echo "PASS: std/os/sysfont.asm proves 0 violations, 0 unproven, 0 findings across all 6 ABIs."

echo "=== 1c. macOS Darwin Payload Build & Root Directory Verification ==="
cat > "$TMP/darwin_sysfont.asm" <<'EOF'
import "std/abi/darwin.asm" as dar
import "std/str.hydro" as str
import "std/cli.hydro" as cli
import "std/unicode.hydro" as uni
import "std/os/darwin_fs.asm" as dfs
import "std/os/sysfont.asm" as sf
org 0x100000000
emit str.text
emit cli.text
emit uni.rodata
emit uni.text
emit dfs.text
emit sf.text
EOF
for dt in darwin_x64 darwin_a64; do
    "$KY" build --target "$dt" "$TMP/darwin_sysfont.asm" -o "$TMP/darwin_sf_${dt}.bin"
    python3 - "$TMP/darwin_sf_${dt}.bin" <<'PYVAL'
import sys
data = open(sys.argv[1], "rb").read()
assert b"Library/Fonts" in data, "missing macOS $HOME/Library/Fonts lookup"
assert b"/Library/Fonts" in data, "missing /Library/Fonts lookup"
assert b"/System/Library/Fonts" in data, "missing /System/Library/Fonts lookup"
assert b"/System/Library/Fonts/Supplemental" in data, "missing Supplemental lookup"
assert b"/usr/bin/fc-match" not in data, "Linux fc-match string leaked into Darwin sysfont"
assert b"XDG_CONFIG_HOME" not in data, "Linux XDG config string leaked into Darwin sysfont"
PYVAL
done
echo "PASS: Darwin sysfont payloads contain macOS font roots and zero Linux fallback leakage."

echo "=== 2. Setup Synthetic Font Tree & Config Fixtures ==="
FONT_DIR="$TMP/fonts"
mkdir -p "$FONT_DIR/sub/deep" "$FONT_DIR/FakeDir.ttf" "$TMP/confd" "$TMP/xdg_cfg/fontconfig" "$TMP/xdg_data/fonts" "$TMP/home/.config"

# Synthetic font files
printf 'TTF_REG'      > "$FONT_DIR/TestMono-Regular.ttf"
printf 'TTF_BOLD'     > "$FONT_DIR/TestMono-Bold.ttf"
printf 'TTF_ITALIC'   > "$FONT_DIR/TestMono-Italic.ttf"
printf 'TTF_LIGHT'    > "$FONT_DIR/TestMono-Light.ttf"
printf 'TTF_SEMIBOLD' > "$FONT_DIR/TestMono-SemiBold.ttf"
printf 'TTC_COLL'     > "$FONT_DIR/CollSans.ttc"
printf 'OTF_IGN'      > "$FONT_DIR/OnlyOtf-Regular.otf"
printf 'SYM_TARGET'   > "$TMP/sym_target.ttf"
ln -sf "$TMP/sym_target.ttf" "$FONT_DIR/SymFont-Regular.ttf"
printf 'NOTO_MONO'    > "$FONT_DIR/NotoSansMono-Regular.ttf"
printf 'NESTED'       > "$FONT_DIR/sub/deep/NestedFont-Regular.ttf"

# Synthetic fonts for sysfont_resolve (in $XDG_DATA_HOME/fonts)
printf 'KDE_REG'      > "$TMP/xdg_data/fonts/KdeMono-Regular.ttf"
printf 'KDE_BOLD'     > "$TMP/xdg_data/fonts/KdeMono-Bold.ttf"
printf 'FC_SANS'      > "$TMP/xdg_data/fonts/FcSans-Regular.ttf"
printf 'SOLO_REG'     > "$TMP/xdg_data/fonts/SoloFont-Regular.ttf"
printf 'SERIF_FB'     > "$TMP/xdg_data/fonts/NotoSerif-Regular.ttf"

# conf.d numeric ordering fixtures: 60-z.conf, 10-mid.conf, 2-first.conf
cat > "$TMP/confd/60-z.conf" <<'EOF'
<fontconfig>
  <alias>
    <family>monospace</family>
    <prefer><family>LateFont</family></prefer>
  </alias>
  <alias>
    <family>sans-serif</family>
    <prefer><family>LateSans</family></prefer>
  </alias>
</fontconfig>
EOF

cat > "$TMP/confd/10-mid.conf" <<'EOF'
<fontconfig>
  <alias>
    <family>monospace</family>
    <prefer><family>MidFont</family></prefer>
  </alias>
  <alias>
    <family>sans-serif</family>
    <prefer><family>MidSans</family></prefer>
  </alias>
</fontconfig>
EOF

cat > "$TMP/confd/2-first.conf" <<'EOF'
<fontconfig>
  <alias>
    <family>monospace</family>
    <prefer><family>FirstFont</family></prefer>
  </alias>
</fontconfig>
EOF

# Synthetic KDE kdeglobals + Fontconfig user fonts.conf
cat > "$TMP/xdg_cfg/kdeglobals" <<'EOF'
[General]
fixed=KdeMono,10,-1,5,50,0,0,0,0,0
EOF

cat > "$TMP/xdg_cfg/fontconfig/fonts.conf" <<'EOF'
<?xml version="1.0"?>
<fontconfig>
  <alias>
    <family>sans-serif</family>
    <prefer>
      <family>FcSans</family>
    </prefer>
  </alias>
</fontconfig>
EOF

# Synthetic valid SFNT / TTC binaries for SFNT parser & sysfont_enumerate tests
ENUM_FONTS="$TMP/enum_home/.local/share/fonts"
mkdir -p "$ENUM_FONTS" "$TMP/sfnt_bins"
python3 - "$ENUM_FONTS" "$TMP/sfnt_bins" <<'PYEOF'
import os, struct, sys

enum_dir, bin_dir = sys.argv[1], sys.argv[2]

def build_name_table(records):
    # records: list of (platformID, encodingID, langID, nameID, raw_bytes)
    count = len(records)
    str_off = 6 + count * 12
    rec_buf = bytearray()
    str_buf = bytearray()
    for plat, enc, lang, nid, raw in records:
        rec_buf += struct.pack('>HHHHHH', plat, enc, lang, nid, len(raw), len(str_buf))
        str_buf += raw
    return struct.pack('>HHH', 0, count, str_off) + bytes(rec_buf) + bytes(str_buf)

def build_post_table(is_fixed_pitch):
    return struct.pack('>IIII', 0x00020000, 0, 0, 1 if is_fixed_pitch else 0) + b'\x00' * 16

def build_os2_table(weight_class, panose3, fs_selection):
    buf = bytearray(68)
    struct.pack_into('>H', buf, 0, 4)
    struct.pack_into('>H', buf, 4, weight_class)
    buf[35] = panose3
    struct.pack_into('>H', buf, 62, fs_selection)
    return bytes(buf)

def build_sfnt(scaler, tables, base_offset=0):
    # tables: list of (4-byte tag, bytes)
    ntbl = len(tables)
    hdr = struct.pack('>IHHHH', scaler, ntbl, 0, 0, 0)
    dir_size = ntbl * 16
    cur_off = base_offset + 12 + dir_size
    dir_buf = bytearray()
    body = bytearray()
    for tag, data in tables:
        dir_buf += struct.pack('>4sIII', tag, 0, cur_off, len(data))
        body += data
        pad = (-len(data)) & 3
        body += b'\x00' * pad
        cur_off += len(data) + pad
    return hdr + bytes(dir_buf) + bytes(body)

def u16be(s):
    return s.encode('utf-16-be')

# 1. Cascadia Mono Regular (UTF-16BE, monospace, Regular)
casc_reg = build_sfnt(0x00010000, [
    (b'OS/2', build_os2_table(400, 9, 0x0040)),
    (b'name', build_name_table([
        (3, 1, 0x0409, 1,  u16be('Cascadia Mono Legacy')),
        (3, 1, 0x0409, 16, u16be('Cascadia Mono')),
        (3, 1, 0x0409, 2,  u16be('Regular')),
    ])),
    (b'post', build_post_table(True)),
])

# 2. Cascadia Mono Bold (UTF-16BE, monospace, Bold)
casc_bold = build_sfnt(0x00010000, [
    (b'OS/2', build_os2_table(700, 9, 0x0020)),
    (b'name', build_name_table([
        (3, 1, 0x0409, 16, u16be('Cascadia Mono')),
        (3, 1, 0x0409, 2,  u16be('Bold')),
    ])),
    (b'post', build_post_table(True)),
])

# 3. Inter Regular ('OTTO', UTF-16BE, proportional, Regular)
inter_reg = build_sfnt(0x4F54544F, [
    (b'OS/2', build_os2_table(400, 3, 0x0040)),
    (b'name', build_name_table([
        (3, 1, 0x0409, 1, u16be('Inter')),
        (3, 1, 0x0409, 2, u16be('Regular')),
    ])),
    (b'post', build_post_table(False)),
])

# 4. MacSans Italic (Mac Roman, proportional, Italic)
mac_it = build_sfnt(0x00010000, [
    (b'OS/2', build_os2_table(400, 2, 0x0001)),
    (b'name', build_name_table([
        (1, 0, 0, 1, b'MacSans'),
        (1, 0, 0, 2, b'Italic'),
    ])),
    (b'post', build_post_table(False)),
])

# 5. CollMono.ttc (TrueType Collection with 2 faces; face 0 at offset 20)
ttc_hdr = struct.pack('>4sIIII', b'ttcf', 0x00010000, 2, 20, 20)
coll_face0 = build_sfnt(0x00010000, [
    (b'name', build_name_table([
        (3, 1, 0x0409, 1, u16be('Coll Mono')),
        (3, 1, 0x0409, 2, u16be('Regular')),
    ])),
    (b'post', build_post_table(True)),
], base_offset=20)
coll_ttc = ttc_hdr + coll_face0

# 6. Malformed / Truncated buffers
bad_trunc = b'\x00\x01\x00\x00\x00\x02\x00\x00'
bad_magic = b'XXXX\x00\x01\x00\x00\x00\x00\x00\x00' + b'\x00' * 16
bad_dir   = struct.pack('>IHHHH', 0x00010000, 100, 0, 0, 0) + b'\x00' * 20
# Valid header, 1 table with u32-overflowing offset+len (0xFFFFFFF0 + 0x100)
bad_oob   = struct.pack('>IHHHH', 0x00010000, 1, 0, 0, 0) + struct.pack('>4sIII', b'name', 0, 0xFFFFFFF0, 0x100)

for name, data in [
    ('casc_reg.ttf', casc_reg),
    ('casc_bold.ttf', casc_bold),
    ('inter_reg.otf', inter_reg),
    ('mac_it.ttf', mac_it),
    ('coll_mono.ttc', coll_ttc),
    ('bad_trunc.bin', bad_trunc),
    ('bad_magic.bin', bad_magic),
    ('bad_dir.bin', bad_dir),
    ('bad_oob.bin', bad_oob),
]:
    with open(os.path.join(bin_dir, name), 'wb') as f:
        f.write(data)

# Populate synthetic user font directory for sysfont_enumerate
for name, data in [
    ('CascadiaMono-Regular.ttf', casc_reg),
    ('CascadiaMono-Bold.ttf', casc_bold),
    ('Inter-Regular.otf', inter_reg),
    ('CollMono.ttc', coll_ttc),
]:
    with open(os.path.join(enum_dir, name), 'wb') as f:
        f.write(data)
PYEOF

echo "=== 3. Build Host-Arch Fake fc-match Helper ==="
case "$(uname -m)" in
    aarch64|arm64) HOST_TARGET="aapcs64" ;;
    x86_64|amd64)  HOST_TARGET="sysv_x64" ;;
    *) echo "FAIL: unsupported host arch $(uname -m)"; exit 1 ;;
esac

cat > "$TMP/fake_fcmatch.asm" <<EOF
import "std/abi/elf64.asm" as elf
import "std/abi/linux.asm" as sys

org 0x400000

ehdr:
    emit elf.elf64_wx_header(entry=_start, base=ehdr, rx_size=text_end - ehdr, rw_off=rw_start - ehdr, rw_vaddr=rw_start, rw_filesz=file_end - rw_start, rw_memsz=mem_end - rw_start)

align 4
_start:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
        let sp0 @ abi.s0, argc @ abi.s1, q @ abi.s2, code @ abi.s3

        if_arch x86
            mov @sp0, rsp
        elseif_arch aarch64
            mov @sp0, sp
        end

        argc = mem64[sp0]
        code = 1
        if argc >=u 5 then
            q = mem64[sp0 + 40]
            a0 = mem8[q]
            if a0 == 'V' then
                addr.near @a1, msg_valid
                movi @a2, msg_valid_end - msg_valid
                code = 0
            elseif a0 == 'C' then
                addr.near @a1, msg_crlf
                movi @a2, msg_crlf_end - msg_crlf
                code = 0
            elseif a0 == 'E' then
                addr.near @a1, msg_valid
                movi @a2, msg_valid_end - msg_valid
                code = 1
            elseif a0 == 'M' then
                addr.near @a1, msg_multi
                movi @a2, msg_multi_end - msg_multi
                code = 0
            elseif a0 == 'X' then
                addr.near @a1, msg_missing
                movi @a2, msg_missing_end - msg_missing
                code = 0
            elseif a0 == 'D' then
                addr.near @a1, msg_dir
                movi @a2, msg_dir_end - msg_dir
                code = 0
            else
                a1 = 0
                a2 = 0
                code = 2
            end
            if a2 ~= 0 then
                a0 = sys.STDOUT
                if_arch x86
                    sys_trap sys.SYS_WRITE
                elseif_arch aarch64
                    sys_trap sys.SYS_WRITE
                end
            end
        end

        a0 = code
        if_arch x86
            sys_trap sys.SYS_EXIT_GROUP
        elseif_arch aarch64
            sys_trap sys.SYS_EXIT_GROUP
        end
    end

msg_valid:
    byte "$FONT_DIR/TestMono-Regular.ttf", 10
msg_valid_end:
msg_crlf:
    byte "$FONT_DIR/TestMono-Regular.ttf", 13, 10
msg_crlf_end:
msg_multi:
    byte "$FONT_DIR/TestMono-Regular.ttf", 10, "$FONT_DIR/TestMono-Bold.ttf", 10
msg_multi_end:
msg_missing:
    byte "/nonexistent_sapphire_sysfont_test.ttf", 10
msg_missing_end:
msg_dir:
    byte "$FONT_DIR/FakeDir.ttf", 10
msg_dir_end:

align 0x1000
text_end:
rw_start:
file_end:
mem_end:
EOF

"$KY" build --target "$HOST_TARGET" "$TMP/fake_fcmatch.asm" -o "$TMP/fake_fcmatch"
chmod +x "$TMP/fake_fcmatch"

echo "=== 4. Build Full Dual-Arch Test Fixture ==="
TEST_REG_PATH="$FONT_DIR/TestMono-Regular.ttf"
TEST_REG_LEN=${#TEST_REG_PATH}
COLL_PATH="$FONT_DIR/CollSans.ttc"
COLL_LEN=${#COLL_PATH}

cat > "$TMP/test_sysfont.asm" <<'EOF'
import "std/abi/elf64.asm" as elf
import "std/abi/linux.asm" as sys
import "std/str.hydro" as str
import "std/cli.hydro" as cli
import "std/unicode.hydro" as uni
import "std/os/linux_fs.asm" as lfs
import "std/os/linux_proc.asm" as proc
import "std/os/sysfont.asm" as sf

org 0x400000

ehdr:
    emit elf.elf64_wx_header(entry=_start, base=ehdr, rx_size=text_end - ehdr, rw_off=rw_start - ehdr, rw_vaddr=rw_start, rw_filesz=file_end - rw_start, rw_memsz=mem_end - rw_start)

emit uni.rodata
emit str.text
emit cli.text
emit uni.text
emit lfs.text
emit proc.text
emit sf.text

contract sys_exit
    inputs    abi.arg0
    outputs   none
    clobbers  abi.ret0, abi.syscall_clobbers, flags
    stack_max 0
    noreturn
end

contract fail_code
    inputs    abi.arg0
    outputs   none
    clobbers  abi.ret0, abi.syscall_clobbers, flags
    stack_max 0
    noreturn
end

contract _start
    inputs    none
    outputs   none
    clobbers  abi.volatile_gp, abi.callee_saved_gp, abi.lr, abi.syscall_clobbers, flags
    stack_max 10240
    noreturn
end

align 4
sys_exit:
    do
        if_arch x86
            sys_trap sys.SYS_EXIT_GROUP
        elseif_arch aarch64
            sys_trap sys.SYS_EXIT_GROUP
        end
    end

fail_code:
    do
        tail_invoke sys_exit
    end

_start:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4
        let res @ abi.ret0
        let tmp @ abi.s0, idx @ abi.s1

        frame save abi.lr, abi.s0, abi.s1, locals(tmp_slot: u64), align 16
            // ================================================================
            // A. sysfont_parse_kdeglobals
            // ================================================================
            // A1. [General] fixed= with CRLF, ignoring [Other] fixed=
            addr.near @a0, kde_doc1
            movi @a1, kde_doc1_end - kde_doc1
            addr.near @a2, s_key_fixed
            addr.near @a3, rw_out1
            a4 = 128
            invoke sf.parse_kdeglobals
            if res ~= 1 then
                a0 = 1
                invoke fail_code
            end
            addr.near @a0, rw_out1
            addr.near @a1, s_exp_jbmono
            invoke str.eq
            if res ~= 1 then
                a0 = 2
                invoke fail_code
            end

            // A2. [General] font= with missing final newline & spaces around '='
            addr.near @a0, kde_doc1
            movi @a1, kde_doc1_end - kde_doc1
            addr.near @a2, s_key_font
            addr.near @a3, rw_out1
            a4 = 128
            invoke sf.parse_kdeglobals
            if res ~= 1 then
                a0 = 3
                invoke fail_code
            end
            addr.near @a0, rw_out1
            addr.near @a1, s_exp_notosans
            invoke str.eq
            if res ~= 1 then
                a0 = 4
                invoke fail_code
            end

            // A3. Exact cap (15 for "JetBrains Mono\0") succeeds; short cap (14) returns 0
            addr.near @a0, kde_doc1
            movi @a1, kde_doc1_end - kde_doc1
            addr.near @a2, s_key_fixed
            addr.near @a3, rw_out1
            a4 = 15
            invoke sf.parse_kdeglobals
            if res ~= 1 then
                a0 = 5
                invoke fail_code
            end
            addr.near @a0, kde_doc1
            movi @a1, kde_doc1_end - kde_doc1
            addr.near @a2, s_key_fixed
            addr.near @a3, rw_out1
            a4 = 14
            invoke sf.parse_kdeglobals
            if res ~= 0 then
                a0 = 6
                invoke fail_code
            end

            // A4. Missing key in [General] -> 0
            addr.near @a0, kde_doc1
            movi @a1, kde_doc1_end - kde_doc1
            addr.near @a2, s_key_missing
            addr.near @a3, rw_out1
            a4 = 128
            invoke sf.parse_kdeglobals
            if res ~= 0 then
                a0 = 7
                invoke fail_code
            end

            // ================================================================
            // B. sysfont_parse_fontconfig
            // ================================================================
            // B1. Comments, attributes, whitespace, multi-alias skip, self-alias skip
            addr.near @a0, fc_doc1
            movi @a1, fc_doc1_end - fc_doc1
            addr.near @a2, s_q_mono
            addr.near @a3, rw_out1
            a4 = 128
            invoke sf.parse_fontconfig
            if res ~= 1 then
                a0 = 10
                invoke fail_code
            end
            addr.near @a0, rw_out1
            addr.near @a1, s_exp_firacode
            invoke str.eq
            if res ~= 1 then
                a0 = 11
                invoke fail_code
            end

            // B2. Miss (alias not present)
            addr.near @a0, fc_doc1
            movi @a1, fc_doc1_end - fc_doc1
            addr.near @a2, s_q_sans
            addr.near @a3, rw_out1
            a4 = 128
            invoke sf.parse_fontconfig
            if res ~= 0 then
                a0 = 12
                invoke fail_code
            end

            // B3. Short cap (9 for "Fira Code\0" needs 10) -> 0; exact cap 10 -> 1
            addr.near @a0, fc_doc1
            movi @a1, fc_doc1_end - fc_doc1
            addr.near @a2, s_q_mono
            addr.near @a3, rw_out1
            a4 = 9
            invoke sf.parse_fontconfig
            if res ~= 0 then
                a0 = 13
                invoke fail_code
            end
            addr.near @a0, fc_doc1
            movi @a1, fc_doc1_end - fc_doc1
            addr.near @a2, s_q_mono
            addr.near @a3, rw_out1
            a4 = 10
            invoke sf.parse_fontconfig
            if res ~= 1 then
                a0 = 14
                invoke fail_code
            end

            // ================================================================
            // C. sysfont_scan_confd (numeric prefix ordering: 2- < 10- < 60-)
            // ================================================================
            // C1. monospace -> "FirstFont" from 2-first.conf (beats 10-mid.conf & 60-z.conf)
            addr.near @a0, p_confd
            addr.near @a1, s_q_mono
            addr.near @a2, rw_out1
            a3 = 128
            invoke sf.scan_confd
            if res ~= 1 then
                a0 = 20
                invoke fail_code
            end
            addr.near @a0, rw_out1
            addr.near @a1, s_exp_first
            invoke str.eq
            if res ~= 1 then
                a0 = 21
                invoke fail_code
            end

            // C2. sans-serif -> "MidSans" from 10-mid.conf (2-first.conf has no sans-serif; 10- beats 60-)
            addr.near @a0, p_confd
            addr.near @a1, s_q_sans
            addr.near @a2, rw_out1
            a3 = 128
            invoke sf.scan_confd
            if res ~= 1 then
                a0 = 22
                invoke fail_code
            end
            addr.near @a0, rw_out1
            addr.near @a1, s_exp_midsans
            invoke str.eq
            if res ~= 1 then
                a0 = 23
                invoke fail_code
            end

            // ================================================================
            // D. sysfont_scan_dir
            // ================================================================
            // D1. TestMono: picks Regular over Italic/Light, Bold over SemiBold
            addr.near @a0, p_fonts
            addr.near @a1, s_fam_testmono
            addr.near @a2, rw_out1
            addr.near @a3, rw_out2
            movi @a4, 512
            invoke sf.scan_dir
            if res ~= 1 then
                a0 = 30
                invoke fail_code
            end
            addr.near @a0, rw_out1
            addr.near @a1, p_exp_tm_reg
            invoke str.eq
            if res ~= 1 then
                a0 = 31
                invoke fail_code
            end
            addr.near @a0, rw_out2
            addr.near @a1, p_exp_tm_bold
            invoke str.eq
            if res ~= 1 then
                a0 = 32
                invoke fail_code
            end

            // D2. .ttc accepted ("CollSans")
            addr.near @a0, p_fonts
            addr.near @a1, s_fam_collsans
            addr.near @a2, rw_out1
            a3 = 0
            movi @a4, 512
            invoke sf.scan_dir
            if res ~= 1 then
                a0 = 33
                invoke fail_code
            end
            addr.near @a0, rw_out1
            addr.near @a1, p_exp_coll
            invoke str.eq
            if res ~= 1 then
                a0 = 34
                invoke fail_code
            end

            // D3. .otf ignored ("OnlyOtf") -> 0
            addr.near @a0, p_fonts
            addr.near @a1, s_fam_onlyotf
            addr.near @a2, rw_out1
            a3 = 0
            movi @a4, 512
            invoke sf.scan_dir
            if res ~= 0 then
                a0 = 35
                invoke fail_code
            end

            // D4. Symlinked .ttf accepted ("SymFont")
            addr.near @a0, p_fonts
            addr.near @a1, s_fam_symfont
            addr.near @a2, rw_out1
            a3 = 0
            movi @a4, 512
            invoke sf.scan_dir
            if res ~= 1 then
                a0 = 36
                invoke fail_code
            end
            addr.near @a0, rw_out1
            addr.near @a1, p_exp_sym
            invoke str.eq
            if res ~= 1 then
                a0 = 37
                invoke fail_code
            end

            // D5. Directory named FakeDir.ttf/ rejected -> 0
            addr.near @a0, p_fonts
            addr.near @a1, s_fam_fakedir
            addr.near @a2, rw_out1
            a3 = 0
            movi @a4, 512
            invoke sf.scan_dir
            if res ~= 0 then
                a0 = 38
                invoke fail_code
            end

            // D6. "Noto Sans" must NOT match NotoSansMono-Regular.ttf -> 0
            addr.near @a0, p_fonts
            addr.near @a1, s_exp_notosans
            addr.near @a2, rw_out1
            a3 = 0
            movi @a4, 512
            invoke sf.scan_dir
            if res ~= 0 then
                a0 = 39
                invoke fail_code
            end

            // D7. "Noto Sans Mono" DOES match NotoSansMono-Regular.ttf -> 1
            addr.near @a0, p_fonts
            addr.near @a1, s_fam_notomono
            addr.near @a2, rw_out1
            a3 = 0
            movi @a4, 512
            invoke sf.scan_dir
            if res ~= 1 then
                a0 = 40
                invoke fail_code
            end

            // D8. Nested subdir (sub/deep/NestedFont-Regular.ttf) -> 1
            addr.near @a0, p_fonts
            addr.near @a1, s_fam_nested
            addr.near @a2, rw_out1
            a3 = 0
            movi @a4, 512
            invoke sf.scan_dir
            if res ~= 1 then
                a0 = 41
                invoke fail_code
            end
            addr.near @a0, rw_out1
            addr.near @a1, p_exp_nested
            invoke str.eq
            if res ~= 1 then
                a0 = 42
                invoke fail_code
            end

            // D9. Exact-fit cap succeeds; 1-byte-short cap fails (single-file family CollSans)
            addr.near @a0, p_fonts
            addr.near @a1, s_fam_collsans
            addr.near @a2, rw_out1
            a3 = 0
            movi @a4, COLL_CAP_EXACT
            invoke sf.scan_dir
            if res ~= 1 then
                a0 = 43
                invoke fail_code
            end
            addr.near @a0, p_fonts
            addr.near @a1, s_fam_collsans
            addr.near @a2, rw_out1
            a3 = 0
            movi @a4, COLL_CAP_SHORT
            invoke sf.scan_dir
            if res ~= 0 then
                a0 = 44
                invoke fail_code
            end

            // ================================================================
            // E. sysfont_fc_match_exe (via fake_fcmatch helper)
            // ================================================================
            // E1. Valid output (envp == NULL)
            addr.near @a0, p_fake_fc
            addr.near @a1, s_fc_valid
            a2 = 0
            addr.near @a3, rw_out1
            movi @a4, 512
            invoke sf.fc_match_exe
            if res ~= 1 then
                a0 = 50
                invoke fail_code
            end
            addr.near @a0, rw_out1
            addr.near @a1, p_exp_tm_reg
            invoke str.eq
            if res ~= 1 then
                a0 = 51
                invoke fail_code
            end

            // E2. CRLF strip
            addr.near @a0, p_fake_fc
            addr.near @a1, s_fc_crlf
            a2 = 0
            addr.near @a3, rw_out1
            movi @a4, 512
            invoke sf.fc_match_exe
            if res ~= 1 then
                a0 = 52
                invoke fail_code
            end
            addr.near @a0, rw_out1
            addr.near @a1, p_exp_tm_reg
            invoke str.eq
            if res ~= 1 then
                a0 = 53
                invoke fail_code
            end

            // E3. Non-zero exit rejected
            addr.near @a0, p_fake_fc
            addr.near @a1, s_fc_err
            a2 = 0
            addr.near @a3, rw_out1
            movi @a4, 512
            invoke sf.fc_match_exe
            if res ~= 0 then
                a0 = 54
                invoke fail_code
            end

            // E4. Multiline rejected
            addr.near @a0, p_fake_fc
            addr.near @a1, s_fc_multi
            a2 = 0
            addr.near @a3, rw_out1
            movi @a4, 512
            invoke sf.fc_match_exe
            if res ~= 0 then
                a0 = 55
                invoke fail_code
            end

            // E5. Missing file path rejected
            addr.near @a0, p_fake_fc
            addr.near @a1, s_fc_missing
            a2 = 0
            addr.near @a3, rw_out1
            movi @a4, 512
            invoke sf.fc_match_exe
            if res ~= 0 then
                a0 = 56
                invoke fail_code
            end

            // E6. Directory named *.ttf rejected
            addr.near @a0, p_fake_fc
            addr.near @a1, s_fc_dir
            a2 = 0
            addr.near @a3, rw_out1
            movi @a4, 512
            invoke sf.fc_match_exe
            if res ~= 0 then
                a0 = 57
                invoke fail_code
            end

            // E7. Short cap rejected
            addr.near @a0, p_fake_fc
            addr.near @a1, s_fc_valid
            a2 = 0
            addr.near @a3, rw_out1
            movi @a4, TEST_REG_CAP_SHORT
            invoke sf.fc_match_exe
            if res ~= 0 then
                a0 = 58
                invoke fail_code
            end

            // ================================================================
            // F. sysfont_resolve end-to-end (SYSFONT_NO_FCMATCH=1)
            // ================================================================
            // F1. Tier 2 KDE (monospace -> kdeglobals fixed=KdeMono -> Reg + Bold)
            addr.near @a0, s_q_mono
            addr.near @a1, synth_envp
            addr.near @a2, rw_out1
            addr.near @a3, rw_out2
            movi @a4, 512
            invoke sf.resolve
            if res ~= 1 then
                a0 = 60
                invoke fail_code
            end
            addr.near @a0, rw_out1
            addr.near @a1, p_exp_kde_reg
            invoke str.eq
            if res ~= 1 then
                a0 = 61
                invoke fail_code
            end
            addr.near @a0, rw_out2
            addr.near @a1, p_exp_kde_bold
            invoke str.eq
            if res ~= 1 then
                a0 = 62
                invoke fail_code
            end

            // F2. NULL query & empty "" query default to "monospace"
            a0 = 0
            addr.near @a1, synth_envp
            addr.near @a2, rw_out1
            a3 = 0
            movi @a4, 512
            invoke sf.resolve
            if res ~= 1 then
                a0 = 63
                invoke fail_code
            end
            addr.near @a0, rw_out1
            addr.near @a1, p_exp_kde_reg
            invoke str.eq
            if res ~= 1 then
                a0 = 64
                invoke fail_code
            end

            addr.near @a0, s_empty
            addr.near @a1, synth_envp
            addr.near @a2, rw_out1
            a3 = 0
            movi @a4, 512
            invoke sf.resolve
            if res ~= 1 then
                a0 = 65
                invoke fail_code
            end
            addr.near @a0, rw_out1
            addr.near @a1, p_exp_kde_reg
            invoke str.eq
            if res ~= 1 then
                a0 = 66
                invoke fail_code
            end

            // F3. Tier 2 Fontconfig (sans-serif -> $XDG_CONFIG_HOME/fontconfig/fonts.conf -> FcSans, Bold copied from Reg!)
            addr.near @a0, s_q_sans
            addr.near @a1, synth_envp
            addr.near @a2, rw_out1
            addr.near @a3, rw_out2
            movi @a4, 512
            invoke sf.resolve
            if res ~= 1 then
                a0 = 67
                invoke fail_code
            end
            addr.near @a0, rw_out1
            addr.near @a1, p_exp_fc_sans
            invoke str.eq
            if res ~= 1 then
                a0 = 68
                invoke fail_code
            end
            addr.near @a0, rw_out2
            addr.near @a1, p_exp_fc_sans
            invoke str.eq
            if res ~= 1 then
                a0 = 69
                invoke fail_code
            end

            // F4. Tier 2 explicit non-generic family ("SoloFont" -> Regular copied into Bold)
            addr.near @a0, s_fam_solo
            addr.near @a1, synth_envp
            addr.near @a2, rw_out1
            addr.near @a3, rw_out2
            movi @a4, 512
            invoke sf.resolve
            if res ~= 1 then
                a0 = 70
                invoke fail_code
            end
            addr.near @a0, rw_out1
            addr.near @a1, p_exp_solo
            invoke str.eq
            if res ~= 1 then
                a0 = 71
                invoke fail_code
            end
            addr.near @a0, rw_out2
            addr.near @a1, p_exp_solo
            invoke str.eq
            if res ~= 1 then
                a0 = 72
                invoke fail_code
            end

            // F5. Tier 3 fallback ("serif" -> NotoSerif-Regular.ttf in $XDG_DATA_HOME/fonts, Bold copied from Reg)
            addr.near @a0, s_q_serif
            addr.near @a1, synth_envp
            addr.near @a2, rw_out1
            addr.near @a3, rw_out2
            movi @a4, 512
            invoke sf.resolve
            if res ~= 1 then
                a0 = 73
                invoke fail_code
            end
            addr.near @a0, rw_out1
            addr.near @a1, p_exp_serif
            invoke str.eq
            if res ~= 1 then
                a0 = 74
                invoke fail_code
            end
            addr.near @a0, rw_out2
            addr.near @a1, p_exp_serif
            invoke str.eq
            if res ~= 1 then
                a0 = 75
                invoke fail_code
            end

            // F6. Edge cases: out_reg == NULL -> 0, cap == 0 -> 0, envp == NULL (non-existent explicit family -> 0, no crash)
            addr.near @a0, s_q_mono
            addr.near @a1, synth_envp
            a2 = 0
            addr.near @a3, rw_out2
            movi @a4, 512
            invoke sf.resolve
            if res ~= 0 then
                a0 = 76
                invoke fail_code
            end

            addr.near @a0, s_q_mono
            addr.near @a1, synth_envp
            addr.near @a2, rw_out1
            addr.near @a3, rw_out2
            a4 = 0
            invoke sf.resolve
            if res ~= 0 then
                a0 = 77
                invoke fail_code
            end

            addr.near @a0, s_fam_nope
            a1 = 0
            addr.near @a2, rw_out1
            addr.near @a3, rw_out2
            movi @a4, 512
            invoke sf.resolve
            // Note: if host has fc-match, it might return a fallback font or 0;
            // either way it must not crash and must return 0 or 1.
            if res >u 1 then
                a0 = 78
                invoke fail_code
            end

            // ================================================================
            // G. sysfont_parse_sfnt (UTF-16BE, OTTO, Mac Roman, TTC, malformed)
            // ================================================================
            // G1. Cascadia Mono Regular (UTF-16BE nameID=16 preferred over 1, mono, non-bold)
            addr.near @a0, bin_casc_reg
            movi @a1, bin_casc_reg_end - bin_casc_reg
            addr.near @a2, rw_meta
            invoke sf.parse_sfnt
            if res ~= 1 then
                a0 = 80
                invoke fail_code
            end
            addr.near @a0, rw_meta
            addr.near @a1, s_exp_casc_mono
            invoke str.eq
            if res ~= 1 then
                a0 = 81
                invoke fail_code
            end
            addr.near @tmp, rw_meta
            a1 = mem32[tmp + sf.SysfontMeta.flags]
            a2 = a1
            a2 &= sf.SYSFONT_FLAG_MONO
            if a2 == 0 then
                a0 = 82
                invoke fail_code
            end
            a2 = a1
            a2 &= sf.SYSFONT_FLAG_BOLD
            if a2 ~= 0 then
                a0 = 83
                invoke fail_code
            end
            a1 = mem32[tmp + sf.SysfontMeta.ttc_count]
            if a1 ~= 1 then
                a0 = 84
                invoke fail_code
            end

            // G2. Cascadia Mono Bold (mono + bold)
            addr.near @a0, bin_casc_bold
            movi @a1, bin_casc_bold_end - bin_casc_bold
            addr.near @a2, rw_meta
            invoke sf.parse_sfnt
            if res ~= 1 then
                a0 = 85
                invoke fail_code
            end
            addr.near @tmp, rw_meta
            a1 = mem32[tmp + sf.SysfontMeta.flags]
            a2 = a1
            a2 &= sf.SYSFONT_FLAG_BOLD
            if a2 == 0 then
                a0 = 86
                invoke fail_code
            end

            // G3. Inter Regular ('OTTO', proportional)
            addr.near @a0, bin_inter_reg
            movi @a1, bin_inter_reg_end - bin_inter_reg
            addr.near @a2, rw_meta
            invoke sf.parse_sfnt
            if res ~= 1 then
                a0 = 87
                invoke fail_code
            end
            addr.near @a0, rw_meta
            addr.near @a1, s_exp_inter
            invoke str.eq
            if res ~= 1 then
                a0 = 88
                invoke fail_code
            end
            addr.near @tmp, rw_meta
            a1 = mem32[tmp + sf.SysfontMeta.flags]
            a2 = a1
            a2 &= sf.SYSFONT_FLAG_MONO
            if a2 ~= 0 then
                a0 = 89
                invoke fail_code
            end
            a2 = a1
            a2 &= sf.SYSFONT_FLAG_MONO_KNOWN
            if a2 == 0 then
                a0 = 90
                invoke fail_code
            end

            // G4. MacSans Italic (Mac Roman, italic)
            addr.near @a0, bin_mac_it
            movi @a1, bin_mac_it_end - bin_mac_it
            addr.near @a2, rw_meta
            invoke sf.parse_sfnt
            if res ~= 1 then
                a0 = 91
                invoke fail_code
            end
            addr.near @a0, rw_meta
            addr.near @a1, s_exp_macsans
            invoke str.eq
            if res ~= 1 then
                a0 = 92
                invoke fail_code
            end
            addr.near @tmp, rw_meta
            a1 = mem32[tmp + sf.SysfontMeta.flags]
            a2 = a1
            a2 &= sf.SYSFONT_FLAG_ITALIC
            if a2 == 0 then
                a0 = 93
                invoke fail_code
            end

            // G5. CollMono.ttc (TTC, 2 faces, mono)
            addr.near @a0, bin_coll_mono
            movi @a1, bin_coll_mono_end - bin_coll_mono
            addr.near @a2, rw_meta
            invoke sf.parse_sfnt
            if res ~= 1 then
                a0 = 94
                invoke fail_code
            end
            addr.near @a0, rw_meta
            addr.near @a1, s_exp_coll_mono
            invoke str.eq
            if res ~= 1 then
                a0 = 95
                invoke fail_code
            end
            addr.near @tmp, rw_meta
            a1 = mem32[tmp + sf.SysfontMeta.ttc_count]
            if a1 ~= 2 then
                a0 = 96
                invoke fail_code
            end

            // G6. Truncated / malformed SFNT buffers fail safely without faulting
            addr.near @a0, bin_bad_trunc
            movi @a1, bin_bad_trunc_end - bin_bad_trunc
            addr.near @a2, rw_meta
            invoke sf.parse_sfnt
            if res ~= 0 then
                a0 = 97
                invoke fail_code
            end

            addr.near @a0, bin_bad_magic
            movi @a1, bin_bad_magic_end - bin_bad_magic
            addr.near @a2, rw_meta
            invoke sf.parse_sfnt
            if res ~= 0 then
                a0 = 98
                invoke fail_code
            end

            addr.near @a0, bin_bad_dir
            movi @a1, bin_bad_dir_end - bin_bad_dir
            addr.near @a2, rw_meta
            invoke sf.parse_sfnt
            if res ~= 0 then
                a0 = 99
                invoke fail_code
            end

            addr.near @a0, bin_bad_oob
            movi @a1, bin_bad_oob_end - bin_bad_oob
            addr.near @a2, rw_meta
            invoke sf.parse_sfnt
            if res ~= 1 then
                a0 = 100
                invoke fail_code
            end
            addr.near @tmp, rw_meta
            a1 = mem8[tmp]
            if a1 ~= 0 then
                a0 = 101
                invoke fail_code
            end

            // ================================================================
            // H. sysfont_enumerate (ALL, MONO, PROP, dedup Reg+Bold, max_entries cap)
            // ================================================================
            // H1. SYSFONT_FILTER_ALL with max_entries=16
            a0 = sf.SYSFONT_FILTER_ALL
            addr.near @a1, enum_envp
            addr.near @a2, rw_entries
            a3 = 16
            invoke sf.enumerate
            tmp = res
            if tmp <u 3 then
                a0 = 110
                invoke fail_code
            end
            // Scan returned entries for "Cascadia Mono" (must have BOTH Reg + Bold + Mono!) and "Inter" (prop)
            idx = 0
            // Use rw_out1[0..3] as found bitmask: bit0=casc, bit1=inter, bit2=coll
            addr.near @a0, rw_out1
            a1 = 0
            mem64[a0] = a1
            while idx <u tmp do
                addr.near @a0, rw_entries
                a1 = idx
                movi @a2, sf.SysfontEntry.SIZE
                a1 *= a2
                a0 += a1
                mem64[stack + frame.tmp_slot] = a0
                addr.near @a1, s_exp_casc_mono
                invoke str.eq
                if res == 1 then
                    a0 = mem64[stack + frame.tmp_slot]
                    a1 = mem32[a0 + sf.SysfontEntry.flags]
                    a2 = a1
                    a2 &= sf.SYSFONT_FLAG_MONO
                    if a2 == 0 then
                        a0 = 111
                        invoke fail_code
                    end
                    a2 = a1
                    a2 &= sf.SYSFONT_FLAG_HAS_REG
                    if a2 == 0 then
                        a0 = 112
                        invoke fail_code
                    end
                    a2 = a1
                    a2 &= sf.SYSFONT_FLAG_HAS_BOLD
                    if a2 == 0 then
                        a0 = 113
                        invoke fail_code
                    end
                    addr.near @a0, rw_out1
                    a1 = mem64[a0]
                    a1 |= 1
                    mem64[a0] = a1
                else
                    a0 = mem64[stack + frame.tmp_slot]
                    addr.near @a1, s_exp_inter
                    invoke str.eq
                    if res == 1 then
                        a0 = mem64[stack + frame.tmp_slot]
                        a1 = mem32[a0 + sf.SysfontEntry.flags]
                        a2 = a1
                        a2 &= sf.SYSFONT_FLAG_MONO
                        if a2 ~= 0 then
                            a0 = 114
                            invoke fail_code
                        end
                        addr.near @a0, rw_out1
                        a1 = mem64[a0]
                        a1 |= 2
                        mem64[a0] = a1
                    else
                        a0 = mem64[stack + frame.tmp_slot]
                        addr.near @a1, s_exp_coll_mono
                        invoke str.eq
                        if res == 1 then
                            addr.near @a0, rw_out1
                            a1 = mem64[a0]
                            a1 |= 4
                            mem64[a0] = a1
                        end
                    end
                end
                idx += 1
            end
            addr.near @a0, rw_out1
            a1 = mem64[a0]
            if a1 ~= 7 then
                a0 = 115
                invoke fail_code
            end

            // H2. SYSFONT_FILTER_MONO: every entry has MONO flag; Inter absent; Cascadia Mono present
            a0 = sf.SYSFONT_FILTER_MONO
            addr.near @a1, enum_envp
            addr.near @a2, rw_entries
            a3 = 16
            invoke sf.enumerate
            tmp = res
            if tmp <u 2 then
                a0 = 116
                invoke fail_code
            end
            addr.near @a0, rw_out1
            a1 = 0
            mem64[a0] = a1
            idx = 0
            while idx <u tmp do
                addr.near @a0, rw_entries
                a1 = idx
                movi @a2, sf.SysfontEntry.SIZE
                a1 *= a2
                a0 += a1
                mem64[stack + frame.tmp_slot] = a0
                a1 = mem32[a0 + sf.SysfontEntry.flags]
                a2 = a1
                a2 &= sf.SYSFONT_FLAG_MONO
                if a2 == 0 then
                    a0 = 117
                    invoke fail_code
                end
                addr.near @a1, s_exp_inter
                invoke str.eq
                if res == 1 then
                    a0 = 118
                    invoke fail_code
                end
                a0 = mem64[stack + frame.tmp_slot]
                addr.near @a1, s_exp_casc_mono
                invoke str.eq
                if res == 1 then
                    addr.near @a0, rw_out1
                    a1 = 1
                    mem64[a0] = a1
                end
                idx += 1
            end
            addr.near @a0, rw_out1
            a1 = mem64[a0]
            if a1 ~= 1 then
                a0 = 119
                invoke fail_code
            end

            // H3. SYSFONT_FILTER_PROP: no entry has MONO flag; Inter present; Cascadia Mono absent
            a0 = sf.SYSFONT_FILTER_PROP
            addr.near @a1, enum_envp
            addr.near @a2, rw_entries
            a3 = 16
            invoke sf.enumerate
            tmp = res
            if tmp <u 1 then
                a0 = 120
                invoke fail_code
            end
            addr.near @a0, rw_out1
            a1 = 0
            mem64[a0] = a1
            idx = 0
            while idx <u tmp do
                addr.near @a0, rw_entries
                a1 = idx
                movi @a2, sf.SysfontEntry.SIZE
                a1 *= a2
                a0 += a1
                mem64[stack + frame.tmp_slot] = a0
                a1 = mem32[a0 + sf.SysfontEntry.flags]
                a2 = a1
                a2 &= sf.SYSFONT_FLAG_MONO
                if a2 ~= 0 then
                    a0 = 121
                    invoke fail_code
                end
                addr.near @a1, s_exp_casc_mono
                invoke str.eq
                if res == 1 then
                    a0 = 122
                    invoke fail_code
                end
                a0 = mem64[stack + frame.tmp_slot]
                addr.near @a1, s_exp_inter
                invoke str.eq
                if res == 1 then
                    addr.near @a0, rw_out1
                    a1 = 1
                    mem64[a0] = a1
                end
                idx += 1
            end
            addr.near @a0, rw_out1
            a1 = mem64[a0]
            if a1 ~= 1 then
                a0 = 123
                invoke fail_code
            end

            // H4. max_entries cap = 1
            a0 = sf.SYSFONT_FILTER_ALL
            addr.near @a1, enum_envp
            addr.near @a2, rw_entries
            a3 = 1
            invoke sf.enumerate
            if res ~= 1 then
                a0 = 124
                invoke fail_code
            end

            // H5. Edge cases: NULL out_entries or max_entries == 0 -> 0
            a0 = sf.SYSFONT_FILTER_ALL
            addr.near @a1, enum_envp
            a2 = 0
            a3 = 16
            invoke sf.enumerate
            if res ~= 0 then
                a0 = 125
                invoke fail_code
            end
            a0 = sf.SYSFONT_FILTER_ALL
            addr.near @a1, enum_envp
            addr.near @a2, rw_entries
            a3 = 0
            invoke sf.enumerate
            if res ~= 0 then
                a0 = 126
                invoke fail_code
            end

            // All checks passed!
            a0 = 0
            invoke sys_exit
        end
    end

// ---- Static Test Documents & Strings ----
kde_doc1:
    byte "[Other]", 13, 10
    byte "fixed=WrongFont,10,-1", 13, 10
    byte "[General]", 13, 10
    byte "fixed_extra=Nope,10", 13, 10
    byte "fixed = JetBrains Mono ,10,-1,5,50", 13, 10
    byte "font = Noto Sans,11,-1"
kde_doc1_end:

fc_doc1:
    byte "<?xml version=\"1.0\"?>", 10
    byte "<fontconfig>", 10
    byte "  <!-- <alias><family>monospace</family><prefer><family>CommentedOut</family></prefer></alias> -->", 10
    byte "  <alias><family>serif</family><prefer><family>WrongSerif</family></prefer></alias>", 10
    byte "  <alias binding=\"same\">", 10
    byte "    <family binding=\"strong\">  Monospace  </family>", 10
    byte "    <prefer>", 10
    byte "      <family>monospace</family>", 10
    byte "      <family>  Fira Code  </family>", 10
    byte "      <family>DejaVu Sans Mono</family>", 10
    byte "    </prefer>", 10
    byte "  </alias>", 10
    byte "</fontconfig>", 10
fc_doc1_end:

s_key_fixed:    byte "fixed", 0
s_key_font:     byte "font", 0
s_key_missing:  byte "nonexistent", 0
s_exp_jbmono:   byte "JetBrains Mono", 0
s_exp_notosans: byte "Noto Sans", 0
s_exp_firacode: byte "Fira Code", 0
s_exp_first:    byte "FirstFont", 0
s_exp_midsans:  byte "MidSans", 0
s_q_mono:       byte "monospace", 0
s_q_sans:       byte "sans-serif", 0
s_q_serif:      byte "serif", 0
s_empty:        byte 0
s_fam_testmono: byte "Test Mono", 0
s_fam_collsans: byte "CollSans", 0
s_fam_onlyotf:  byte "OnlyOtf", 0
s_fam_symfont:  byte "SymFont", 0
s_fam_fakedir:  byte "FakeDir", 0
s_fam_notomono: byte "Noto Sans Mono", 0
s_fam_nested:   byte "NestedFont", 0
s_fam_solo:     byte "SoloFont", 0
s_fam_nope:     byte "NoSuchFontFamilyXYZ123", 0
s_fc_valid:     byte "Valid", 0
s_fc_crlf:      byte "CRLF", 0
s_fc_err:       byte "ErrExit", 0
s_fc_multi:     byte "Multi", 0
s_fc_missing:   byte "Missing", 0
s_fc_dir:       byte "DirTtf", 0
s_exp_casc_mono: byte "Cascadia Mono", 0
s_exp_inter:    byte "Inter", 0
s_exp_macsans:  byte "MacSans", 0
s_exp_coll_mono: byte "Coll Mono", 0
EOF

cat >> "$TMP/test_sysfont.asm" <<EOF
TEST_REG_CAP_EXACT = $((TEST_REG_LEN + 1))
TEST_REG_CAP_SHORT = $TEST_REG_LEN
COLL_CAP_EXACT = $((COLL_LEN + 1))
COLL_CAP_SHORT = $COLL_LEN

p_confd:        byte "$TMP/confd", 0
p_fonts:        byte "$FONT_DIR", 0
p_fake_fc:      byte "$TMP/fake_fcmatch", 0
p_exp_tm_reg:   byte "$FONT_DIR/TestMono-Regular.ttf", 0
p_exp_tm_bold:  byte "$FONT_DIR/TestMono-Bold.ttf", 0
p_exp_coll:     byte "$FONT_DIR/CollSans.ttc", 0
p_exp_sym:      byte "$FONT_DIR/SymFont-Regular.ttf", 0
p_exp_nested:   byte "$FONT_DIR/sub/deep/NestedFont-Regular.ttf", 0
p_exp_kde_reg:  byte "$TMP/xdg_data/fonts/KdeMono-Regular.ttf", 0
p_exp_kde_bold: byte "$TMP/xdg_data/fonts/KdeMono-Bold.ttf", 0
p_exp_fc_sans:  byte "$TMP/xdg_data/fonts/FcSans-Regular.ttf", 0
p_exp_solo:     byte "$TMP/xdg_data/fonts/SoloFont-Regular.ttf", 0
p_exp_serif:    byte "$TMP/xdg_data/fonts/NotoSerif-Regular.ttf", 0

e_home:         byte "HOME=$TMP/home", 0
e_enum_home:    byte "HOME=$TMP/enum_home", 0
e_xdg_cfg:      byte "XDG_CONFIG_HOME=$TMP/xdg_cfg", 0
e_xdg_data:     byte "XDG_DATA_HOME=$TMP/xdg_data", 0
e_no_fc:        byte "SYSFONT_NO_FCMATCH=1", 0

align 8
synth_envp:
    qword e_home, e_xdg_cfg, e_xdg_data, e_no_fc, 0
enum_envp:
    qword e_enum_home, 0

align 4
bin_casc_reg:   incbin "$TMP/sfnt_bins/casc_reg.ttf"
bin_casc_reg_end:
align 4
bin_casc_bold:  incbin "$TMP/sfnt_bins/casc_bold.ttf"
bin_casc_bold_end:
align 4
bin_inter_reg:  incbin "$TMP/sfnt_bins/inter_reg.otf"
bin_inter_reg_end:
align 4
bin_mac_it:     incbin "$TMP/sfnt_bins/mac_it.ttf"
bin_mac_it_end:
align 4
bin_coll_mono:  incbin "$TMP/sfnt_bins/coll_mono.ttc"
bin_coll_mono_end:
align 4
bin_bad_trunc:  incbin "$TMP/sfnt_bins/bad_trunc.bin"
bin_bad_trunc_end:
align 4
bin_bad_magic:  incbin "$TMP/sfnt_bins/bad_magic.bin"
bin_bad_magic_end:
align 4
bin_bad_dir:    incbin "$TMP/sfnt_bins/bad_dir.bin"
bin_bad_dir_end:
align 4
bin_bad_oob:    incbin "$TMP/sfnt_bins/bad_oob.bin"
bin_bad_oob_end:

align 0x1000
text_end:
rw_start:
rw_out1: fill 512, 0
rw_out2: fill 512, 0
align 8
rw_tmp_slot: qword 0
rw_meta: fill sf.SysfontMeta.SIZE, 0
align 8
rw_entries: fill sf.SysfontEntry.SIZE * 16, 0
file_end:
mem_end:
EOF

echo "=== 5. Multi-Target Contract Check (sysv_x64,aapcs64) ==="
set +e
CHECK_OUT=$("$KY" check --target sysv_x64,aapcs64 --contracts "$TMP/test_sysfont.asm" 2>&1)
CHECK_RC=$?
set -e
printf '%s\n' "$CHECK_OUT"
if [ "$CHECK_RC" -ne 0 ]; then
    echo "FAIL: sapphire check exited with status $CHECK_RC"
    exit 1
fi
if printf '%s\n' "$CHECK_OUT" | grep -E '^\[(VIOLATED|UNPROVEN)' >/dev/null; then
    echo "FAIL: contract check had VIOLATED or UNPROVEN entries!"
    exit 1
fi
SUMMARY_OK=$(printf '%s\n' "$CHECK_OUT" | grep -c '0 violated, 0 unproven, 0 findings' || true)
if [ "$SUMMARY_OK" -lt 2 ]; then
    echo "FAIL: expected both targets to have 0 violated, 0 unproven, 0 findings (got $SUMMARY_OK)"
    exit 1
fi
for sym in sf.resolve sf.fc_match_exe sf.parse_kdeglobals sf.parse_fontconfig sf.scan_confd sf.scan_dir sf.parse_sfnt sf.enumerate; do
    cnt=$(printf '%s\n' "$CHECK_OUT" | grep -c "^\[PROVEN  \] ${sym} " || true)
    if [ "$cnt" -ne 2 ]; then
        echo "FAIL: expected $sym PROVEN on both targets (got $cnt)"
        exit 1
    fi
done
echo "PASS: All contracts in std/os/sysfont.asm are PROVEN on sysv_x64 and aapcs64."

echo "=== 5b. Multi-Target Windows Contract Check & PE64 Build (win64_a64, win64_x64) ==="
cat > "$TMP/chk_win_sysfont.asm" <<'EOF'
org 0x1000
import "std/os/win32_fs.asm" as wfs
import "std/os/win32_proc.asm" as wproc
import "std/os/sysfont.asm" as sf
emit wfs.text
emit wproc.text
emit sf.text
emit wfs.iat
emit wproc.iat
emit wfs.idt
emit wproc.idt
emit wfs.rdata
emit wproc.rdata
EOF

set +e
WIN_CHECK_OUT=$("$KY" check --target win64_a64,win64_x64 --contracts "$TMP/chk_win_sysfont.asm" 2>&1)
WIN_CHECK_RC=$?
set -e
printf '%s\n' "$WIN_CHECK_OUT"
if [ "$WIN_CHECK_RC" -ne 0 ]; then
    echo "FAIL: sapphire check on win64_a64,win64_x64 exited with status $WIN_CHECK_RC"
    exit 1
fi
WIN_SUMMARY_OK=$(printf '%s\n' "$WIN_CHECK_OUT" | grep -c '0 violated, 0 unproven, 0 findings' || true)
if [ "$WIN_SUMMARY_OK" -lt 2 ]; then
    echo "FAIL: expected both Windows targets to have 0 violated, 0 unproven, 0 findings (got $WIN_SUMMARY_OK)"
    exit 1
fi
for sym in sf.parse_sfnt sf.resolve_win sf.enumerate; do
    cnt=$(printf '%s\n' "$WIN_CHECK_OUT" | grep -c "^\[PROVEN  \] ${sym} " || true)
    if [ "$cnt" -ne 2 ]; then
        echo "FAIL: expected $sym PROVEN on both win64 targets (got $cnt)"
        exit 1
    fi
done

cat > "$TMP/win_pe_sysfont.asm" <<'EOF'
org 0
import "std/abi/pe64.asm" as pe
import "std/abi/win32.asm" as w32
import "std/pe64_exe.asm" as peexe
import "std/os/win32_fs.asm" as wfs
import "std/os/win32_proc.asm" as wproc
import "std/os/sysfont.asm" as sf

emit peexe.headers(machine=pe.PE_HOST_MACHINE, entry=main_entry, text_start=text_start, text_end=text_end, rdata_start=rdata_start, rdata_end=rdata_end, data_start=data_start, data_vsize=0x4000, import_rva=idt_start, import_size=idt_end - idt_start, iat_rva=iat_start, iat_size=iat_end - iat_start)

text_start:
emit wfs.text
emit wproc.text
emit sf.text

if_arch aarch64
align 4
main_entry:
    frame save x29, x30, align 16
        mov x0, 0
        mov x1, 0
        addr x2, d_meta
        bl sf.parse_sfnt
        mov x0, 0
        addr x1, d_reg
        addr x2, d_bold
        mov x3, 256
        bl sf.resolve_win
        mov x0, sf.SYSFONT_FILTER_MONO
        mov x1, 0
        addr x2, d_entries
        mov x3, 4
        bl sf.enumerate
        mov x0, 0
    end
    ret
elseif_arch x86_64
align 16
main_entry:
    frame outargs 32, align 16
        xor ecx, ecx
        xor edx, edx
        lea r8, [rip + d_meta]
        call sf.parse_sfnt
        xor ecx, ecx
        lea rdx, [rip + d_reg]
        lea r8, [rip + d_bold]
        mov r9d, 256
        call sf.resolve_win
        mov ecx, sf.SYSFONT_FILTER_MONO
        xor edx, edx
        lea r8, [rip + d_entries]
        mov r9d, 4
        call sf.enumerate
        xor eax, eax
    end
    ret
end
text_end:

align 0x1000
rdata_start:
iat_start:
emit wfs.iat
emit wproc.iat
iat_end:
idt_start:
emit wfs.idt
emit wproc.idt
fill 20, 0
idt_end:
emit wfs.rdata
emit wproc.rdata
align 0x1000
rdata_end:

align 0x1000
data_start:
d_meta:    fill sf.SysfontMeta.SIZE, 0
d_reg:     fill 256, 0
d_bold:    fill 256, 0
d_entries: fill sf.SysfontEntry.SIZE * 4, 0
EOF

for wt in win64_a64 win64_x64; do
    "$KY" build --target "$wt" "$TMP/win_pe_sysfont.asm" -o "$TMP/win_sysfont_${wt}.exe"
    wsz=$(wc -c < "$TMP/win_sysfont_${wt}.exe")
    if [ "$wsz" -lt 512 ]; then
        echo "FAIL: PE64 build for $wt too small ($wsz bytes)"
        exit 1
    fi
    magic=$(head -c 2 "$TMP/win_sysfont_${wt}.exe")
    if [ "$magic" != "MZ" ]; then
        echo "FAIL: PE64 build for $wt missing MZ magic"
        exit 1
    fi
done
echo "PASS: Windows contracts PROVEN (0 findings) and PE64 builds succeeded on win64_a64 & win64_x64."

echo "=== 6. Build Freestanding W^X ELF64 Binaries (aapcs64 & sysv_x64) ==="
"$KY" build --target aapcs64 "$TMP/test_sysfont.asm" -o "$TMP/test_a64"
"$KY" build --target sysv_x64 "$TMP/test_sysfont.asm" -o "$TMP/test_x64"
chmod +x "$TMP/test_a64" "$TMP/test_x64"
echo "PASS: Built test_a64 ($(wc -c < "$TMP/test_a64")B) and test_x64 ($(wc -c < "$TMP/test_x64")B)."

echo "=== 7. Execute aapcs64 ==="
if [ -n "$RUN_A64" ]; then
    "$RUN_A64" "$TMP/test_a64"
else
    "$TMP/test_a64"
fi
echo "PASS: aapcs64 execution succeeded (exit 0)."

echo "=== 8. Execute sysv_x64 ==="
if [ -n "$RUN_X64" ]; then
    "$RUN_X64" "$TMP/test_x64"
else
    "$TMP/test_x64"
fi
echo "PASS: sysv_x64 execution succeeded (exit 0)."

echo "=== ALL TESTS PASSED ==="
