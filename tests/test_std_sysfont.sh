#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
KY="$ROOT/kyogre"
QEMU_X64="/usr/local/bin/qemu-x86_64"

TMP="$(mktemp -d /tmp/opencode/test_std_sysfont.XXXXXX)"
trap 'rm -rf "$TMP"' EXIT

echo "=== 1. Import-Only 0-Byte Guarantee (aapcs64 & sysv_x64) ==="
cat > "$TMP/import_only.asm" <<'EOF'
import "std/os/sysfont.asm" as sf
EOF

for target in aapcs64 sysv_x64; do
    "$KY" build --target "$target" -I "$ROOT" "$TMP/import_only.asm" -o "$TMP/imp_${target}.bin"
    sz=$(wc -c < "$TMP/imp_${target}.bin")
    if [ "$sz" -ne 0 ]; then
        echo "FAIL: import-only emitted $sz bytes on $target (expected 0)"
        exit 1
    fi
done
echo "PASS: Import-only emits 0 bytes on both aapcs64 and sysv_x64."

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

echo "=== 3. Build Host-Arch Fake fc-match Helper ==="
case "$(uname -m)" in
    aarch64|arm64) HOST_TARGET="aapcs64" ;;
    x86_64|amd64)  HOST_TARGET="sysv_x64" ;;
    *) echo "FAIL: unsupported host arch $(uname -m)"; exit 1 ;;
esac

cat > "$TMP/fake_fcmatch.asm" <<EOF
import "std/abi/elf64.asm" as elf
import "std/abi/linux.asm" as sys

if_arch x86
    bits 64
end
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
    byte "/nonexistent_kyogre_sysfont_test.ttf", 10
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

"$KY" build --target "$HOST_TARGET" -I "$ROOT" "$TMP/fake_fcmatch.asm" -o "$TMP/fake_fcmatch"
chmod +x "$TMP/fake_fcmatch"

echo "=== 4. Build Full Dual-Arch Test Fixture ==="
TEST_REG_PATH="$FONT_DIR/TestMono-Regular.ttf"
TEST_REG_LEN=${#TEST_REG_PATH}
COLL_PATH="$FONT_DIR/CollSans.ttc"
COLL_LEN=${#COLL_PATH}

cat > "$TMP/test_sysfont.asm" <<'EOF'
import "std/abi/elf64.asm" as elf
import "std/abi/linux.asm" as sys
import "std/str.asm" as str
import "std/cli_posix.asm" as cli
import "std/os/linux_fs.asm" as lfs
import "std/os/linux_proc.asm" as proc
import "std/os/sysfont.asm" as sf

if_arch x86
    bits 64
end
org 0x400000

ehdr:
    emit elf.elf64_wx_header(entry=_start, base=ehdr, rx_size=text_end - ehdr, rw_off=rw_start - ehdr, rw_vaddr=rw_start, rw_filesz=file_end - rw_start, rw_memsz=mem_end - rw_start)

emit str.text
emit cli.text
emit lfs.text
emit proc.text
emit sf.text

contract sys_exit
    inputs    abi.arg0
    outputs   none
    clobbers  abi.syscall_clobbers, flags
    stack_max 0
    noreturn
end

contract fail_code
    inputs    abi.arg0
    outputs   none
    clobbers  abi.syscall_clobbers, flags
    stack_max 0
    noreturn
end

contract _start
    inputs    none
    outputs   none
    clobbers  abi.volatile_gp, abi.callee_saved_gp, abi.lr, abi.syscall_clobbers, flags
    stack_max 7168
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
        let tmp @ abi.s0

        frame save abi.lr, abi.s0, align 16
            // ================================================================
            // A. sysfont_parse_kdeglobals
            // ================================================================
            // A1. [General] fixed= with CRLF, ignoring [Other] fixed=
            addr.near @a0, kde_doc1
            movi @a1, kde_doc1_end - kde_doc1
            addr.near @a2, s_key_fixed
            addr.near @a3, rw_out1
            a4 = 128
            invoke sf.sysfont_parse_kdeglobals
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
            invoke sf.sysfont_parse_kdeglobals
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
            invoke sf.sysfont_parse_kdeglobals
            if res ~= 1 then
                a0 = 5
                invoke fail_code
            end
            addr.near @a0, kde_doc1
            movi @a1, kde_doc1_end - kde_doc1
            addr.near @a2, s_key_fixed
            addr.near @a3, rw_out1
            a4 = 14
            invoke sf.sysfont_parse_kdeglobals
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
            invoke sf.sysfont_parse_kdeglobals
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
            invoke sf.sysfont_parse_fontconfig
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
            invoke sf.sysfont_parse_fontconfig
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
            invoke sf.sysfont_parse_fontconfig
            if res ~= 0 then
                a0 = 13
                invoke fail_code
            end
            addr.near @a0, fc_doc1
            movi @a1, fc_doc1_end - fc_doc1
            addr.near @a2, s_q_mono
            addr.near @a3, rw_out1
            a4 = 10
            invoke sf.sysfont_parse_fontconfig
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
            invoke sf.sysfont_scan_confd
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
            invoke sf.sysfont_scan_confd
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
            invoke sf.sysfont_scan_dir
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
            invoke sf.sysfont_scan_dir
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
            invoke sf.sysfont_scan_dir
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
            invoke sf.sysfont_scan_dir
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
            invoke sf.sysfont_scan_dir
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
            invoke sf.sysfont_scan_dir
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
            invoke sf.sysfont_scan_dir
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
            invoke sf.sysfont_scan_dir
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
            invoke sf.sysfont_scan_dir
            if res ~= 1 then
                a0 = 43
                invoke fail_code
            end
            addr.near @a0, p_fonts
            addr.near @a1, s_fam_collsans
            addr.near @a2, rw_out1
            a3 = 0
            movi @a4, COLL_CAP_SHORT
            invoke sf.sysfont_scan_dir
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
            invoke sf.sysfont_fc_match_exe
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
            invoke sf.sysfont_fc_match_exe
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
            invoke sf.sysfont_fc_match_exe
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
            invoke sf.sysfont_fc_match_exe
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
            invoke sf.sysfont_fc_match_exe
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
            invoke sf.sysfont_fc_match_exe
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
            invoke sf.sysfont_fc_match_exe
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
            invoke sf.sysfont_resolve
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
            invoke sf.sysfont_resolve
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
            invoke sf.sysfont_resolve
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
            invoke sf.sysfont_resolve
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
            invoke sf.sysfont_resolve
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
            invoke sf.sysfont_resolve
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
            invoke sf.sysfont_resolve
            if res ~= 0 then
                a0 = 76
                invoke fail_code
            end

            addr.near @a0, s_q_mono
            addr.near @a1, synth_envp
            addr.near @a2, rw_out1
            addr.near @a3, rw_out2
            a4 = 0
            invoke sf.sysfont_resolve
            if res ~= 0 then
                a0 = 77
                invoke fail_code
            end

            addr.near @a0, s_fam_nope
            a1 = 0
            addr.near @a2, rw_out1
            addr.near @a3, rw_out2
            movi @a4, 512
            invoke sf.sysfont_resolve
            // Note: if host has fc-match, it might return a fallback font or 0;
            // either way it must not crash and must return 0 or 1.
            if res >u 1 then
                a0 = 78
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
e_xdg_cfg:      byte "XDG_CONFIG_HOME=$TMP/xdg_cfg", 0
e_xdg_data:     byte "XDG_DATA_HOME=$TMP/xdg_data", 0
e_no_fc:        byte "SYSFONT_NO_FCMATCH=1", 0

align 8
synth_envp:
    qword e_home, e_xdg_cfg, e_xdg_data, e_no_fc, 0

align 0x1000
text_end:
rw_start:
rw_out1: fill 512, 0
rw_out2: fill 512, 0
file_end:
mem_end:
EOF

echo "=== 5. Multi-Target Contract Check (sysv_x64,aapcs64) ==="
set +e
CHECK_OUT=$("$KY" check --target sysv_x64,aapcs64 --contracts -I "$ROOT" "$TMP/test_sysfont.asm" 2>&1)
CHECK_RC=$?
set -e
printf '%s\n' "$CHECK_OUT"
if [ "$CHECK_RC" -ne 0 ]; then
    echo "FAIL: kyogre check exited with status $CHECK_RC"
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
for sym in sf.sysfont_resolve sf.sysfont_fc_match_exe sf.sysfont_parse_kdeglobals sf.sysfont_parse_fontconfig sf.sysfont_scan_confd sf.sysfont_scan_dir; do
    cnt=$(printf '%s\n' "$CHECK_OUT" | grep -c "^\[PROVEN  \] ${sym} " || true)
    if [ "$cnt" -ne 2 ]; then
        echo "FAIL: expected $sym PROVEN on both targets (got $cnt)"
        exit 1
    fi
done
echo "PASS: All contracts in std/os/sysfont.asm are PROVEN with 0 violated, 0 unproven, 0 findings on both targets."

echo "=== 6. Build Freestanding W^X ELF64 Binaries (aapcs64 & sysv_x64) ==="
"$KY" build --target aapcs64 -I "$ROOT" "$TMP/test_sysfont.asm" -o "$TMP/test_a64"
"$KY" build --target sysv_x64 -I "$ROOT" "$TMP/test_sysfont.asm" -o "$TMP/test_x64"
chmod +x "$TMP/test_a64" "$TMP/test_x64"
echo "PASS: Built test_a64 ($(wc -c < "$TMP/test_a64")B) and test_x64 ($(wc -c < "$TMP/test_x64")B)."

echo "=== 7. Execute Natively (aapcs64) ==="
"$TMP/test_a64"
echo "PASS: Native aapcs64 execution succeeded (exit 0)."

echo "=== 8. Execute via qemu-x86_64 (sysv_x64) ==="
"$QEMU_X64" "$TMP/test_x64"
echo "PASS: Emulated sysv_x64 execution succeeded (exit 0)."

echo "=== ALL TESTS PASSED ==="
