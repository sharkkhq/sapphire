#!/usr/bin/env bash
# tests/test_std_macho_gui_exe.sh — Issue #196 Verification Suite:
#   - std/macho64_exe.asm: composable chained-fixups header, dylib_*, dylib_cmd_begin,
#                          got_slot/got_slot_last, got_{darwin,mac_ext,metal,audio}_procs,
#                          fixups_begin/fixup_imp, upgraded got_cocoa & got_metal_cocoa (full MacExtProcs + x64 stret)
#   - std/host_exe.asm: SUBSYSTEM_GUI/CUI/CONSOLE, subsystem & custom Win64 rdata/IAT/IDT overrides,
#                       turnkey 6-ABI GUI spine (header_gui, header_gui_metal, rdata_gui, got_gui*, linkedit_gui*)
set -euo pipefail
ulimit -c 0 2>/dev/null || true

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"

SAPPHIRE="${SAPPHIRE:-./sapphire}"
source "$ROOT/tests/test_common.sh"

TMP="$(mktemp -d "${TMPDIR:-/tmp/opencode}/test_std_macho_gui_exe.XXXXXX")"
trap 'rm -rf "$TMP"' EXIT

ALL_ABIS=(sysv_x64 aapcs64 darwin_a64 darwin_x64 win64_x64 win64_a64)

echo "=== 1. Zero-Byte-On-Import & Constants Check (All 6 ABIs) ==="
cat > "$TMP/zero_import.asm" <<'EOF'
import "std/macho64_exe.asm" as mo_exe
import "std/host_exe.asm" as host

assert host.SUBSYSTEM_GUI == 2
assert host.SUBSYSTEM_CUI == 3
assert host.SUBSYSTEM_CONSOLE == 3

assert mo_exe.COCOA_DARWIN_PROCS_OFF == 0
assert mo_exe.COCOA_MAC_EXT_PROCS_OFF == 112
assert mo_exe.METAL_PROCS_OFF == 0
assert mo_exe.METAL_COCOA_DARWIN_PROCS_OFF == 48
assert mo_exe.METAL_COCOA_MAC_EXT_PROCS_OFF == 160

if_arch aarch64
	assert mo_exe.PAGE_SIZE == 0x4000
elseif_arch x86_64
	assert mo_exe.PAGE_SIZE == 0x1000
end
EOF

for tgt in "${ALL_ABIS[@]}"; do
	"$SAPPHIRE" build --target "$tgt" "$TMP/zero_import.asm" -o "$TMP/zero_${tgt}.bin"
	sz="$(wc -c < "$TMP/zero_${tgt}.bin" | tr -d ' ')"
	test "$sz" -eq 0 || { echo "FAIL: $tgt emitted $sz bytes on import"; exit 1; }
done
echo "PASS: 0 bytes emitted on import and all constants verified across all 6 ABIs."

echo "=== 2. 6-ABI Unemitted, Pin-Safe, Lint & Format Gate ==="
"$SAPPHIRE" check --target sysv_x64,aapcs64,darwin_a64,darwin_x64,win64_x64,win64_a64 \
	--check-unemitted --std-pin --pin-safe --lint --fmt std/macho64_exe.asm
"$SAPPHIRE" check --target sysv_x64,aapcs64,darwin_a64,darwin_x64,win64_x64,win64_a64 \
	--check-unemitted --std-pin --pin-safe --lint --fmt std/host_exe.asm
echo "PASS: std/macho64_exe.asm and std/host_exe.asm pass --check-unemitted --std-pin --pin-safe --lint --fmt across all 6 ABIs."

echo "=== 2b. Darwin Audio V2 Constants, 0-Byte Import & Contract Proofs ==="
cat > "$TMP/audio_v2_consts.asm" <<'EOF'
import "std/os/audio.asm" as audio
assert audio.DARWIN_AUDIO_PROCS_MAGIC == 0x4151554555453031
assert audio.DARWIN_AUDIO_PROCS_V2_MAGIC == 0x4151554555453032
assert audio.DarwinAudioProcs.SIZE == 64
assert audio.DarwinAudioProcsV2.SIZE == 72
assert audio.DarwinAudioProcsV2.ALIGN == 8
assert audio.DarwinAudioProcsV2.set_property == 64
assert audio.PA_CHANNELS_MAX == 32
EOF
for tgt in darwin_a64 darwin_x64; do
	"$SAPPHIRE" build --target "$tgt" "$TMP/audio_v2_consts.asm" -o "$TMP/audio_consts_${tgt}.bin"
	sz="$(wc -c < "$TMP/audio_consts_${tgt}.bin" | tr -d ' ')"
	test "$sz" -eq 0 || { echo "FAIL: audio import on $tgt emitted $sz bytes"; exit 1; }
done
cat > "$TMP/check_audio_darwin.asm" <<'EOF'
pin rt @ darwin_a64:x28, darwin_x64:r15
import "std/os/audio.asm" as audio
org 0x100000000
emit audio.text
EOF
out_audio_darwin="$("$SAPPHIRE" check --target darwin_a64,darwin_x64 --contracts "$TMP/check_audio_darwin.asm" 2>&1)"
if [ "$(printf '%s\n' "$out_audio_darwin" | grep -c '0 violated, 0 unproven, 0 findings')" -ne 2 ]; then
	printf '%s\n' "$out_audio_darwin"
	echo "FAIL: Darwin audio contract proof failed"
	exit 1
fi
out_audio_fmt="$("$SAPPHIRE" check --target darwin_a64,darwin_x64 --contracts --lint --fmt --pin-safe std/os/audio.asm 2>&1)"
if [ "$(printf '%s\n' "$out_audio_fmt" | grep -c '0 violated, 0 unproven, 0 findings')" -ne 2 ]; then
	printf '%s\n' "$out_audio_fmt"
	echo "FAIL: Darwin audio direct check failed"
	exit 1
fi
echo "PASS: std/os/audio.asm zero-byte import, V2 constants, lint/fmt/pin-safe & contract proofs pass on darwin_a64 & darwin_x64."

echo "=== 3. Single Cross-OS GUI Spine (host.header_gui) Across All 6 ABIs ==="
cat > "$TMP/gui_spine.asm" <<'EOF'
import "std/host_exe.asm" as host

pin rt @ sysv_x64:r15, aapcs64:x28

org host.ORG_BASE

emit host.header_gui(entry=host._start, text_end=text_end, data_start=data_start, data_end=data_end, mem_end=mem_end)
emit host.start_main(entry_fn=main)

contract main
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.volatile_gp, abi.lr, flags
	stack_max 32
	stack_net 0
end

align 16
main:
	do
		let p @ abi.t0, v @ abi.t1, r0 @ abi.ret0
		frame save abi.lr, align 16
			addr.near @p, app_magic
			v = mem64[p]
			v += 1
			mem64[p] = v
			addr.near @p, bss_scratch
			mem64[p] = v
			r0 = mem64[p]
			movi @v, 0x1338
			r0 -= v
		end
		ret
	end

align host.PAGE_SIZE
text_end:
emit host.rdata_gui
data_start:
emit host.got_gui
app_magic:
	qword 0x1337
align host.PAGE_SIZE
data_end:
emit host.linkedit_gui
region bss, nobits, address=data_end
bss_scratch:
	reserve u8[4096]
mem_end:
end
EOF

"$SAPPHIRE" check --target sysv_x64,aapcs64,darwin_a64,darwin_x64,win64_x64,win64_a64 \
	--contracts "$TMP/gui_spine.asm"

for tgt in "${ALL_ABIS[@]}"; do
	if [[ "$tgt" == darwin_* ]]; then
		"$SAPPHIRE" build --target "$tgt" --sign-macho "$TMP/gui_spine.asm" -o "$TMP/gui_${tgt}"
	else
		"$SAPPHIRE" build --target "$tgt" "$TMP/gui_spine.asm" -o "$TMP/gui_${tgt}"
	fi
	chmod +x "$TMP/gui_${tgt}"
done

# 3a. Execute Linux sysv_x64 natively & aapcs64 via qemu-aarch64
set +e
run_x64 "$TMP/gui_sysv_x64"
rc_x64=$?
run_a64 "$TMP/gui_aapcs64"
rc_a64=$?
set -e
test "$rc_x64" -eq 0 || { echo "FAIL: gui_sysv_x64 exited with $rc_x64 (expected 0)"; exit 1; }
test "$rc_a64" -eq 0 || { echo "FAIL: gui_aapcs64 exited with $rc_a64 (expected 0)"; exit 1; }
echo "PASS: Linux GUI spine executed cleanly on sysv_x64 (rc=0) and aapcs64 (rc=0)."

# 3b. Build Metal GUI Spine (host.header_gui_metal) across all 6 ABIs (--sign-macho on Darwin)
sed -e 's/header_gui(/header_gui_metal(/g' \
    -e 's/got_gui/got_gui_metal/g' \
    -e 's/linkedit_gui/linkedit_gui_metal/g' \
    "$TMP/gui_spine.asm" > "$TMP/gui_metal_spine.asm"

for tgt in "${ALL_ABIS[@]}"; do
	if [[ "$tgt" == darwin_* ]]; then
		"$SAPPHIRE" build --target "$tgt" --sign-macho "$TMP/gui_metal_spine.asm" -o "$TMP/gui_metal_${tgt}"
	else
		"$SAPPHIRE" build --target "$tgt" "$TMP/gui_metal_spine.asm" -o "$TMP/gui_metal_${tgt}"
	fi
	chmod +x "$TMP/gui_metal_${tgt}"
done

set +e
run_x64 "$TMP/gui_metal_sysv_x64"
rc_mx64=$?
run_a64 "$TMP/gui_metal_aapcs64"
rc_ma64=$?
set -e
test "$rc_mx64" -eq 0 || { echo "FAIL: gui_metal_sysv_x64 exited with $rc_mx64 (expected 0)"; exit 1; }
test "$rc_ma64" -eq 0 || { echo "FAIL: gui_metal_aapcs64 exited with $rc_ma64 (expected 0)"; exit 1; }
echo "PASS: Linux Metal GUI spine executed cleanly on sysv_x64 (rc=0) and aapcs64 (rc=0)."

echo "=== 4. Verify Win64 PE32+ GUI Subsystem & Imports via llvm-readobj ==="
for tgt in win64_x64 win64_a64; do
	OUT="$(llvm-readobj --file-header --coff-imports "$TMP/gui_${tgt}")"
	printf '%s\n' "$OUT" | grep -q "IMAGE_SUBSYSTEM_WINDOWS_GUI (0x2)" || { printf '%s\n' "$OUT"; echo "FAIL: $tgt missing IMAGE_SUBSYSTEM_WINDOWS_GUI"; exit 1; }
	printf '%s\n' "$OUT" | grep -q "Name: KERNEL32.dll" || { printf '%s\n' "$OUT"; echo "FAIL: $tgt missing KERNEL32.dll"; exit 1; }
	printf '%s\n' "$OUT" | grep -q "Name: USER32.dll" || { printf '%s\n' "$OUT"; echo "FAIL: $tgt missing USER32.dll"; exit 1; }
	printf '%s\n' "$OUT" | grep -q "Name: GDI32.dll" || { printf '%s\n' "$OUT"; echo "FAIL: $tgt missing GDI32.dll"; exit 1; }
	printf '%s\n' "$OUT" | grep -q "Symbol: CreateWindowExA" || { printf '%s\n' "$OUT"; echo "FAIL: $tgt missing CreateWindowExA"; exit 1; }
	printf '%s\n' "$OUT" | grep -q "Symbol: ReleaseCapture" || { printf '%s\n' "$OUT"; echo "FAIL: $tgt missing ReleaseCapture"; exit 1; }
	printf '%s\n' "$OUT" | grep -q "Symbol: LoadCursorA" || { printf '%s\n' "$OUT"; echo "FAIL: $tgt missing LoadCursorA"; exit 1; }
	printf '%s\n' "$OUT" | grep -q "Symbol: SetWindowTextA" || { printf '%s\n' "$OUT"; echo "FAIL: $tgt missing SetWindowTextA"; exit 1; }
	printf '%s\n' "$OUT" | grep -q "Symbol: SetWindowLongPtrA" || { printf '%s\n' "$OUT"; echo "FAIL: $tgt missing SetWindowLongPtrA"; exit 1; }
	printf '%s\n' "$OUT" | grep -q "Symbol: GetWindowLongPtrA" || { printf '%s\n' "$OUT"; echo "FAIL: $tgt missing GetWindowLongPtrA"; exit 1; }
	printf '%s\n' "$OUT" | grep -q "Symbol: SetDIBitsToDevice" || { printf '%s\n' "$OUT"; echo "FAIL: $tgt missing SetDIBitsToDevice"; exit 1; }
	printf '%s\n' "$OUT" | grep -q "Symbol: StretchDIBits" || { printf '%s\n' "$OUT"; echo "FAIL: $tgt missing StretchDIBits"; exit 1; }
done
echo "PASS: win64_x64 & win64_a64 PE32+ GUI headers verified via llvm-readobj (Subsystem=2, KERNEL32+USER32+GDI32)."

echo "=== 5. Verify Custom Win64 Subsystem & DLL Override Composition (host.k32_*) ==="
cat > "$TMP/win_custom.asm" <<'EOF'
import "std/host_exe.asm" as host

org host.ORG_BASE

if_abi win64
	dll_import my_u32, "USER32.dll"
		MessageBoxA
	end
end

emit host.header(entry=host._start, text_end=text_end, data_start=data_start, data_end=data_end, mem_end=mem_end, subsystem=host.SUBSYSTEM_GUI, rdata_start=custom_rdata_start, rdata_end=custom_rdata_end, import_rva=custom_idt_start, import_size=custom_idt_end - custom_idt_start, iat_rva=custom_iat_start, iat_size=custom_iat_end - custom_iat_start)
emit host.start_main(entry_fn=main)

align 16
main:
	do
		let r0 @ abi.ret0
		r0 = 0
		ret
	end

align host.PAGE_SIZE
text_end:
custom_rdata_start:
custom_iat_start:
	emit host.k32_iat
	emit my_u32_iat
custom_iat_end:
custom_idt_start:
	emit host.k32_idt
	emit my_u32_idt
	fill 20, 0
custom_idt_end:
	emit host.k32_rdata
	emit my_u32_rdata
	align host.PAGE_SIZE
custom_rdata_end:
data_start:
	qword 1
align host.PAGE_SIZE
data_end:
mem_end:
EOF

for tgt in win64_x64 win64_a64; do
	"$SAPPHIRE" build --target "$tgt" "$TMP/win_custom.asm" -o "$TMP/win_custom_${tgt}"
	OUT="$(llvm-readobj --file-header --coff-imports "$TMP/win_custom_${tgt}")"
	printf '%s\n' "$OUT" | grep -q "IMAGE_SUBSYSTEM_WINDOWS_GUI (0x2)" || { printf '%s\n' "$OUT"; echo "FAIL: win_custom $tgt subsystem"; exit 1; }
	printf '%s\n' "$OUT" | grep -q "Name: KERNEL32.dll" || { printf '%s\n' "$OUT"; echo "FAIL: win_custom $tgt KERNEL32"; exit 1; }
	printf '%s\n' "$OUT" | grep -q "Symbol: MessageBoxA" || { printf '%s\n' "$OUT"; echo "FAIL: win_custom $tgt MessageBoxA"; exit 1; }
done
echo "PASS: Custom Win64 subsystem + host.k32_* DLL import composition verified on win64_x64 & win64_a64."

echo "=== 5b. Verify Composable Win64 header_gui + host.gui_{iat,idt,rdata} Composition ==="
cat > "$TMP/win_gui_compose.asm" <<'EOF'
import "std/host_exe.asm" as host

org host.ORG_BASE

if_abi win64
	dll_import extra_dwm, "dwmapi.dll"
		DwmSetWindowAttribute
	end
end

emit host.header_gui(entry=host._start, text_end=text_end, data_start=data_start, data_end=data_end, mem_end=mem_end, rdata_start=comp_rdata_start, rdata_end=comp_rdata_end, import_rva=comp_idt_start, import_size=comp_idt_end - comp_idt_start, iat_rva=comp_iat_start, iat_size=comp_iat_end - comp_iat_start)
emit host.start_main(entry_fn=main)

align 16
main:
	do
		let r0 @ abi.ret0
		r0 = 0
		ret
	end

align host.PAGE_SIZE
text_end:
comp_rdata_start:
comp_iat_start:
	emit host.gui_iat
	emit extra_dwm_iat
comp_iat_end:
comp_idt_start:
	emit host.gui_idt
	emit extra_dwm_idt
	fill 20, 0
comp_idt_end:
	emit host.gui_rdata
	emit extra_dwm_rdata
	align host.PAGE_SIZE
comp_rdata_end:
data_start:
	qword 1
align host.PAGE_SIZE
data_end:
mem_end:
EOF

for tgt in win64_x64 win64_a64; do
	"$SAPPHIRE" build --target "$tgt" "$TMP/win_gui_compose.asm" -o "$TMP/win_gui_compose_${tgt}"
	OUT="$(llvm-readobj --file-header --coff-imports "$TMP/win_gui_compose_${tgt}")"
	printf '%s\n' "$OUT" | grep -q "IMAGE_SUBSYSTEM_WINDOWS_GUI (0x2)" || { printf '%s\n' "$OUT"; echo "FAIL: win_gui_compose $tgt subsystem"; exit 1; }
	printf '%s\n' "$OUT" | grep -q "Symbol: SetDIBitsToDevice" || { printf '%s\n' "$OUT"; echo "FAIL: win_gui_compose $tgt SetDIBitsToDevice"; exit 1; }
	printf '%s\n' "$OUT" | grep -q "Symbol: ReleaseCapture" || { printf '%s\n' "$OUT"; echo "FAIL: win_gui_compose $tgt ReleaseCapture"; exit 1; }
	printf '%s\n' "$OUT" | grep -q "Symbol: LoadCursorA" || { printf '%s\n' "$OUT"; echo "FAIL: win_gui_compose $tgt LoadCursorA"; exit 1; }
	printf '%s\n' "$OUT" | grep -q "Symbol: SetWindowTextA" || { printf '%s\n' "$OUT"; echo "FAIL: win_gui_compose $tgt SetWindowTextA"; exit 1; }
	printf '%s\n' "$OUT" | grep -q "Name: dwmapi.dll" || { printf '%s\n' "$OUT"; echo "FAIL: win_gui_compose $tgt dwmapi.dll"; exit 1; }
	printf '%s\n' "$OUT" | grep -q "Symbol: DwmSetWindowAttribute" || { printf '%s\n' "$OUT"; echo "FAIL: win_gui_compose $tgt DwmSetWindowAttribute"; exit 1; }
done
echo "PASS: Composable Win64 header_gui + host.gui_{iat,idt,rdata} verified on win64_x64 & win64_a64."

echo "=== 6. Verify Darwin Mach-O GUI & Metal GUI Spines via llvm-readobj + Chained-Fixups Walk ==="
for tgt in darwin_a64 darwin_x64; do
	for kind in gui gui_metal; do
		BIN="$TMP/${kind}_${tgt}"
		OUT="$(llvm-readobj --file-header --macho-segment --sections --needed-libs "$BIN")"
		printf '%s\n' "$OUT" | grep -q "Name: __DATA" || { printf '%s\n' "$OUT"; echo "FAIL: $BIN missing __DATA"; exit 1; }
		printf '%s\n' "$OUT" | grep -q "Name: __data" || { printf '%s\n' "$OUT"; echo "FAIL: $BIN missing __data"; exit 1; }
		printf '%s\n' "$OUT" | grep -q "Name: __bss" || { printf '%s\n' "$OUT"; echo "FAIL: $BIN missing __bss"; exit 1; }
		printf '%s\n' "$OUT" | grep -q "Name: __LINKEDIT" || { printf '%s\n' "$OUT"; echo "FAIL: $BIN missing __LINKEDIT"; exit 1; }
		printf '%s\n' "$OUT" | grep -q "AppKit.framework" || { printf '%s\n' "$OUT"; echo "FAIL: $BIN missing AppKit"; exit 1; }
		printf '%s\n' "$OUT" | grep -q "CoreGraphics.framework" || { printf '%s\n' "$OUT"; echo "FAIL: $BIN missing CoreGraphics"; exit 1; }
		if [[ "$kind" == "gui_metal" ]]; then
			printf '%s\n' "$OUT" | grep -q "Metal.framework" || { printf '%s\n' "$OUT"; echo "FAIL: $BIN missing Metal"; exit 1; }
		fi
	done
done

python3 - "$TMP" <<'PY'
import struct, sys

tmp = sys.argv[1]

def walk_macho(path, expect_cputype, expect_page, expect_metal, expect_stret, expect_magic_off):
    data = open(path, "rb").read()
    magic, cputype, cpusub, filetype, ncmds, sizeofcmds, flags, resv = struct.unpack_from("<IIIIIIII", data, 0)
    assert magic == 0xfeedfacf and cputype == expect_cputype and filetype == 2
    off = 32
    segs = {}
    cf = None
    cs = None
    dylibs = []
    for _ in range(ncmds):
        cmd, cmdsize = struct.unpack_from("<II", data, off)
        if cmd == 0x19:
            segname = data[off+8:off+24].split(b"\0", 1)[0].decode()
            vmaddr, vmsize, fileoff, filesize, maxp, initp, nsects, sflags = struct.unpack_from("<QQQQIIII", data, off+24)
            sects = []
            soff = off + 72
            for _ in range(nsects):
                sname = data[soff:soff+16].split(b"\0", 1)[0].decode()
                saddr, ssize, sfoff, salign, _, _, stype = struct.unpack_from("<QQIIIII", data, soff+32)
                sects.append((sname, saddr, ssize, sfoff, stype))
                soff += 80
            segs[segname] = (vmaddr, vmsize, fileoff, filesize, sects)
        elif cmd == 0x0c:
            noff = struct.unpack_from("<I", data, off+8)[0]
            dylibs.append(data[off+noff:off+cmdsize].split(b"\0", 1)[0].decode())
        elif cmd == 0x80000034:
            cf = struct.unpack_from("<II", data, off+8)
        elif cmd == 0x1d:
            cs = struct.unpack_from("<II", data, off+8)
        off += cmdsize
    assert off == 32 + sizeofcmds
    assert cf is not None, f"{path}: missing LC_DYLD_CHAINED_FIXUPS"
    assert cs is not None, f"{path}: missing LC_CODE_SIGNATURE"
    d_vm, d_vmsz, d_foff, d_fsz, d_sects = segs["__DATA"]
    assert d_sects[0][0] == "__data" and d_sects[0][4] == 0
    assert d_sects[1][0] == "__bss" and d_sects[1][2] == 4096 and d_sects[1][4] == 1
    assert segs["__LINKEDIT"][0] == d_vm + d_vmsz

    # Verify user .data global right after unpadded GOT!
    user_magic = struct.unpack_from("<Q", data, d_foff + expect_magic_off)[0]
    assert user_magic == 0x1337, f"{path}: user .data global at +{expect_magic_off} is {hex(user_magic)}, expected 0x1337"

    # Parse dyld_chained_fixups_header and walk the ENTIRE bind chain in __DATA!
    cf_off, cf_sz = cf
    ver, starts_off, imps_off, syms_off, imp_cnt, imp_fmt, syms_fmt = struct.unpack_from("<IIIIIII", data, cf_off)
    assert ver == 0 and imp_fmt == 1
    # Decode import table
    syms = []
    for i in range(imp_cnt):
        ent = struct.unpack_from("<I", data, cf_off + imps_off + i * 4)[0]
        lib_ord = ent & 0xff
        name_off = ent >> 9
        s_start = cf_off + syms_off + name_off
        s_end = data.index(b"\0", s_start)
        syms.append((lib_ord, data[s_start:s_end].decode()))

    # Walk chain in __DATA starting from page_start[0]
    seg_info_off = struct.unpack_from("<I", data, cf_off + starts_off + 12)[0]
    page_size, ptr_fmt, seg_off, _, page_cnt, first_slot = struct.unpack_from("<HHQIHH", data, cf_off + starts_off + seg_info_off + 4)
    assert page_size == expect_page and ptr_fmt == 2 and seg_off == d_foff and page_cnt == 1

    bound_names = []
    cur = first_slot
    while True:
        val = struct.unpack_from("<Q", data, d_foff + cur)[0]
        assert (val >> 63) == 1, f"{path}: slot at +{cur} is not a bind"
        ord_idx = val & 0xffffff
        nxt = (val >> 51) & 0xfff
        assert ord_idx < imp_cnt, f"{path}: slot at +{cur} ordinal {ord_idx} >= {imp_cnt}"
        bound_names.append((cur, syms[ord_idx][1]))
        if nxt == 0:
            break
        cur += nxt * 4

    names_set = {n for _, n in bound_names}
    for req in [
        "_CGColorSpaceCreateWithName",
        "_kCGColorSpaceSRGB",
        "_CGAssociateMouseAndMouseCursorPosition",
        "_CGWarpMouseCursorPosition",
        "_CGDisplayHideCursor",
        "_CGDisplayShowCursor",
    ]:
        assert req in names_set, f"{path}: missing MacExtProcs bind {req}"
    if expect_metal:
        assert "_MTLCreateSystemDefaultDevice" in names_set
    if expect_stret:
        assert "_objc_msgSend_stret" in names_set
    else:
        assert "_objc_msgSend_stret" not in names_set

for tgt, cpu, pg, stret in [("darwin_a64", 0x0100000c, 0x4000, False), ("darwin_x64", 0x01000007, 0x1000, True)]:
    walk_macho(f"{tmp}/gui_{tgt}", cpu, pg, False, stret, 160)
    walk_macho(f"{tmp}/gui_metal_{tgt}", cpu, pg, True, stret, 208)

print("PASS: darwin_a64 & darwin_x64 GUI + Metal GUI Mach-O headers, full MacExtProcs bind chains, user .data & LC_CODE_SIGNATURE verified.")
PY

echo "=== 7. Custom Composable Mach-O Binary (dylib_audiotoolbox + dylib_cmd_begin + got_audio_procs + got_slot + fixups_begin) ==="
cat > "$TMP/composable_macho.asm" <<'EOF'
org 0x100000000
import "std/macho64_exe.asm" as mo_exe

mach_hdr:
	emit mo_exe.hdr_chained_begin(cmds_end=mo_exe.cmds_end, entry=mo_exe._start, base=mach_hdr, text_end=text_end, data_seg=data_seg, linkedit_seg=linkedit_seg, linkedit_end=linkedit_end, num_dylibs=4, data_end=data_end, bss_size=8192)
	emit mo_exe.dylib_libsystem
	emit mo_exe.dylib_audiotoolbox
	emit mo_exe.dylib_coreaudio
	emit mo_exe.dylib_cmd_begin(cmd_end=cf_dylib_end, cur_ver=0x08000000, compat_ver=0x00960000)
		byte "/System/Library/Frameworks/CoreFoundation.framework/Versions/A/CoreFoundation", 0
		align 8
	cf_dylib_end:
	emit mo_exe.hdr_chained_end(entry=mo_exe._start, base=mach_hdr)

emit mo_exe.start_main(entry_fn=app_main)

app_main:
	do
		let r0 @ abi.ret0
		r0 = 0
		ret
	end

text_end:
align mo_exe.PAGE_SIZE

data_seg:
got_first:
	emit mo_exe.got_slot(imp=0, next_slot=audio_first_bind)
	qword 0xCAFEBABE
audio_procs:
	// +0 is DARWIN_AUDIO_PROCS_MAGIC; +8 is first AudioQueue bind slot!
	emit mo_exe.got_audio_procs(imp_base=1, next_slot=cf_slot)
audio_first_bind = audio_procs + 8
cf_slot:
	emit mo_exe.got_slot_last(imp=8)
align mo_exe.PAGE_SIZE
data_end:

linkedit_seg:
	emit mo_exe.fixups_begin(base=mach_hdr, data_seg=data_seg, linkedit_seg=linkedit_seg, imports_lbl=cf_imports, syms_lbl=cf_syms, num_imports=9, first_slot_off=0)
cf_imports:
	emit mo_exe.fixup_imp(ord=1, sym_lbl=sym0, syms_lbl=cf_syms)
	dword 2 | ((sym1 - cf_syms) << 9)
	dword 2 | ((sym2 - cf_syms) << 9)
	dword 2 | ((sym3 - cf_syms) << 9)
	dword 2 | ((sym4 - cf_syms) << 9)
	dword 2 | ((sym5 - cf_syms) << 9)
	dword 2 | ((sym6 - cf_syms) << 9)
	dword 2 | ((sym7 - cf_syms) << 9)
	dword 4 | ((sym8 - cf_syms) << 9)
cf_syms:
	byte 0
sym0: byte "_getpid", 0
sym1: byte "_AudioQueueNewOutput", 0
sym2: byte "_AudioQueueAllocateBuffer", 0
sym3: byte "_AudioQueueEnqueueBuffer", 0
sym4: byte "_AudioQueueStart", 0
sym5: byte "_AudioQueuePause", 0
sym6: byte "_AudioQueueStop", 0
sym7: byte "_AudioQueueDispose", 0
sym8: byte "_CFRunLoopGetCurrent", 0
align 16
linkedit_end:
EOF

for tgt in darwin_a64 darwin_x64; do
	"$SAPPHIRE" build --target "$tgt" --sign-macho "$TMP/composable_macho.asm" -o "$TMP/composable_${tgt}"
	OUT="$(llvm-readobj --file-header --macho-segment --sections --needed-libs "$TMP/composable_${tgt}")"
	printf '%s\n' "$OUT" | grep -q "AudioToolbox.framework" || { printf '%s\n' "$OUT"; echo "FAIL: $tgt missing AudioToolbox"; exit 1; }
	printf '%s\n' "$OUT" | grep -q "CoreAudio.framework" || { printf '%s\n' "$OUT"; echo "FAIL: $tgt missing CoreAudio"; exit 1; }
	printf '%s\n' "$OUT" | grep -q "CoreFoundation.framework" || { printf '%s\n' "$OUT"; echo "FAIL: $tgt missing CoreFoundation"; exit 1; }
done

python3 - "$TMP/composable_darwin_a64" "$TMP/composable_darwin_x64" <<'PY'
import struct, sys

for path, expect_cpu, expect_page in [(sys.argv[1], 0x0100000c, 0x4000), (sys.argv[2], 0x01000007, 0x1000)]:
    data = open(path, "rb").read()
    magic, cpu, _, ft, ncmds, sizeofcmds, _, _ = struct.unpack_from("<IIIIIIII", data, 0)
    assert magic == 0xfeedfacf and cpu == expect_cpu and ft == 2 and ncmds == 14  # 9 + 4 dylibs + LC_CODE_SIGNATURE
    off = 32
    segs = {}
    cf = None
    cs = None
    for _ in range(ncmds):
        cmd, cmdsize = struct.unpack_from("<II", data, off)
        if cmd == 0x19:
            segname = data[off+8:off+24].split(b"\0", 1)[0].decode()
            vmaddr, vmsize, fileoff, filesize = struct.unpack_from("<QQQQ", data, off+24)
            segs[segname] = (vmaddr, vmsize, fileoff, filesize)
        elif cmd == 0x80000034:
            cf = struct.unpack_from("<II", data, off+8)
        elif cmd == 0x1d:
            cs = struct.unpack_from("<II", data, off+8)
        off += cmdsize
    assert off == 32 + sizeofcmds and cf is not None and cs is not None
    d_foff = segs["__DATA"][2]
    assert struct.unpack_from("<Q", data, d_foff + 8)[0] == 0xCAFEBABE
    assert struct.unpack_from("<Q", data, d_foff + 16)[0] == 0x4151554555453031  # DARWIN_AUDIO_PROCS_MAGIC

    # Walk the entire composed chain (9 binds: _getpid -> 7 AudioQueue procs -> _CFRunLoopGetCurrent)
    cf_off, _ = cf
    _, starts_off, imps_off, syms_off, imp_cnt, _, _ = struct.unpack_from("<IIIIIII", data, cf_off)
    assert imp_cnt == 9
    syms = []
    for i in range(imp_cnt):
        ent = struct.unpack_from("<I", data, cf_off + imps_off + i * 4)[0]
        s0 = cf_off + syms_off + (ent >> 9)
        syms.append((ent & 0xff, data[s0:data.index(b"\0", s0)].decode()))

    bound = []
    cur = 0
    while True:
        val = struct.unpack_from("<Q", data, d_foff + cur)[0]
        assert (val >> 63) == 1
        bound.append(syms[val & 0xffffff])
        nxt = (val >> 51) & 0xfff
        if nxt == 0:
            break
        cur += nxt * 4

    assert bound == [
        (1, "_getpid"),
        (2, "_AudioQueueNewOutput"),
        (2, "_AudioQueueAllocateBuffer"),
        (2, "_AudioQueueEnqueueBuffer"),
        (2, "_AudioQueueStart"),
        (2, "_AudioQueuePause"),
        (2, "_AudioQueueStop"),
        (2, "_AudioQueueDispose"),
        (4, "_CFRunLoopGetCurrent"),
    ], f"{path}: unexpected bind chain {bound}"

print("PASS: Custom composable Mach-O (AudioToolbox + CoreAudio + CoreFoundation + got_slot + got_audio_procs + --sign-macho) verified on darwin_a64 & darwin_x64.")
PY

echo "=== 8. Composable DarwinAudioProcsV2 GOT Block (72B, 8 chained bind slots + _AudioQueueSetProperty) ==="
cat > "$TMP/composable_v2.asm" <<'EOF'
org 0x100000000
import "std/macho64_exe.asm" as mo_exe

mach_hdr:
	emit mo_exe.hdr_chained_begin(cmds_end=mo_exe.cmds_end, entry=mo_exe._start, base=mach_hdr, text_end=text_end, data_seg=data_seg, linkedit_seg=linkedit_seg, linkedit_end=linkedit_end, num_dylibs=2, data_end=data_end, bss_size=0)
	emit mo_exe.dylib_libsystem
	emit mo_exe.dylib_audiotoolbox
	emit mo_exe.hdr_chained_end(entry=mo_exe._start, base=mach_hdr)

emit mo_exe.start_main(entry_fn=app_main)

app_main:
	do
		let r0 @ abi.ret0
		r0 = 0
		ret
	end

text_end:
align mo_exe.PAGE_SIZE

data_seg:
	emit mo_exe.got_audio_procs_v2(imp_base=1, next_slot=sentinel_slot)
sentinel_slot:
	emit mo_exe.got_slot_last(imp=0)
align mo_exe.PAGE_SIZE
data_end:

linkedit_seg:
	emit mo_exe.fixups_begin(base=mach_hdr, data_seg=data_seg, linkedit_seg=linkedit_seg, imports_lbl=v2_imports, syms_lbl=v2_syms, num_imports=9, first_slot_off=8)
v2_imports:
	emit mo_exe.fixup_imp(ord=1, sym_lbl=sym0, syms_lbl=v2_syms)
	dword 2 | ((sym1 - v2_syms) << 9)
	dword 2 | ((sym2 - v2_syms) << 9)
	dword 2 | ((sym3 - v2_syms) << 9)
	dword 2 | ((sym4 - v2_syms) << 9)
	dword 2 | ((sym5 - v2_syms) << 9)
	dword 2 | ((sym6 - v2_syms) << 9)
	dword 2 | ((sym7 - v2_syms) << 9)
	dword 2 | ((sym8 - v2_syms) << 9)
v2_syms:
	byte 0
sym0: byte "_getpid", 0
sym1: byte "_AudioQueueNewOutput", 0
sym2: byte "_AudioQueueAllocateBuffer", 0
sym3: byte "_AudioQueueEnqueueBuffer", 0
sym4: byte "_AudioQueueStart", 0
sym5: byte "_AudioQueuePause", 0
sym6: byte "_AudioQueueStop", 0
sym7: byte "_AudioQueueDispose", 0
sym8: byte "_AudioQueueSetProperty", 0
align 16
linkedit_end:
EOF

for tgt in darwin_a64 darwin_x64; do
	"$SAPPHIRE" build --target "$tgt" --sign-macho "$TMP/composable_v2.asm" -o "$TMP/composable_v2_${tgt}"
	OUT="$(llvm-readobj --file-header --needed-libs "$TMP/composable_v2_${tgt}")"
	printf '%s\n' "$OUT" | grep -q "AudioToolbox.framework" || { printf '%s\n' "$OUT"; echo "FAIL: $tgt missing AudioToolbox"; exit 1; }
done

python3 - "$TMP/composable_v2_darwin_a64" "$TMP/composable_v2_darwin_x64" <<'PY'
import struct, sys

for path, expect_cpu in [(sys.argv[1], 0x0100000c), (sys.argv[2], 0x01000007)]:
    data = open(path, "rb").read()
    magic, cpu, _, ft, ncmds, sizeofcmds, _, _ = struct.unpack_from("<IIIIIIII", data, 0)
    assert magic == 0xfeedfacf and cpu == expect_cpu and ft == 2 and ncmds == 12  # 9 + 2 dylibs + LC_CODE_SIGNATURE
    off = 32
    segs = {}
    cf = None
    for _ in range(ncmds):
        cmd, cmdsize = struct.unpack_from("<II", data, off)
        if cmd == 0x19:
            segname = data[off+8:off+24].split(b"\0", 1)[0].decode()
            vmaddr, vmsize, fileoff, filesize = struct.unpack_from("<QQQQ", data, off+24)
            segs[segname] = (vmaddr, vmsize, fileoff, filesize)
        elif cmd == 0x80000034:
            cf = struct.unpack_from("<II", data, off+8)
        off += cmdsize
    assert off == 32 + sizeofcmds and cf is not None
    d_foff = segs["__DATA"][2]
    assert struct.unpack_from("<Q", data, d_foff + 0)[0] == 0x4151554555453032  # DARWIN_AUDIO_PROCS_V2_MAGIC

    cf_off, _ = cf
    _, starts_off, imps_off, syms_off, imp_cnt, _, _ = struct.unpack_from("<IIIIIII", data, cf_off)
    assert imp_cnt == 9
    syms = []
    for i in range(imp_cnt):
        ent = struct.unpack_from("<I", data, cf_off + imps_off + i * 4)[0]
        s0 = cf_off + syms_off + (ent >> 9)
        syms.append((ent & 0xff, data[s0:data.index(b"\0", s0)].decode()))

    # Verify exact 72B layout: +0 magic, +8..+64 eight chained bind slots (imp_base+0..7)
    for i in range(8):
        q = struct.unpack_from("<Q", data, d_foff + 8 + i * 8)[0]
        assert (q >> 63) == 1, f"{path}: V2 slot {i} is not a bind"
        assert q & 0xffffff == 1 + i, f"{path}: V2 slot {i} import index {q & 0xffffff} != {1 + i}"
        assert (q >> 51) & 0xfff == 2, f"{path}: V2 slot {i} next delta != 2"
    assert struct.unpack_from("<Q", data, d_foff + 72)[0] == 0x8000000000000000  # sentinel got_slot_last binds import 0

    seg_info_off = struct.unpack_from("<I", data, cf_off + starts_off + 12)[0]
    _, _, _, _, _, first_slot = struct.unpack_from("<HHQIHH", data, cf_off + starts_off + seg_info_off + 4)
    assert first_slot == 8, f"{path}: first_slot_off {first_slot} != 8"

    bound = []
    offsets = []
    cur = first_slot
    while True:
        offsets.append(cur)
        val = struct.unpack_from("<Q", data, d_foff + cur)[0]
        assert (val >> 63) == 1
        bound.append(syms[val & 0xffffff])
        nxt = (val >> 51) & 0xfff
        if nxt == 0:
            break
        cur += nxt * 4

    assert offsets == [8, 16, 24, 32, 40, 48, 56, 64, 72], f"{path}: unexpected slot offsets {offsets}"
    assert bound == [
        (2, "_AudioQueueNewOutput"),
        (2, "_AudioQueueAllocateBuffer"),
        (2, "_AudioQueueEnqueueBuffer"),
        (2, "_AudioQueueStart"),
        (2, "_AudioQueuePause"),
        (2, "_AudioQueueStop"),
        (2, "_AudioQueueDispose"),
        (2, "_AudioQueueSetProperty"),
        (1, "_getpid"),
    ], f"{path}: unexpected V2 bind chain {bound}"

print("PASS: got_audio_procs_v2 emits exact 72B layout (magic + 8 chained bind slots ending in _AudioQueueSetProperty) on darwin_a64 & darwin_x64.")
PY

echo "=== ALL STD_MACHO_GUI_EXE (ISSUE #196) TESTS PASSED ==="
