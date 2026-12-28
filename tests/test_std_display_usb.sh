#!/usr/bin/env bash
# tests/test_std_display_usb.sh — Dual-Arch Verification Suite for Issue #109
# Modules: std/display/{edid,dpcd}.asm, std/usb/{desc,xhci,hid}.asm
set -euo pipefail
source "$(dirname "$0")/test_common.sh"
ulimit -c 0 2>/dev/null || true

SAPPHIRE="${SAPPHIRE:-./sapphire}"
HYDRO="${HYDRO:-./hydro}"
TMP="$(mktemp -d /tmp/opencode/test_std_display_usb.XXXXXX)"
trap 'rm -rf "$TMP"' EXIT

MODULES=(
	std/display/edid.hydro
	std/display/dpcd.hydro
	std/usb/desc.hydro
	std/usb/xhci.hydro
	std/usb/hid.hydro
)

echo "=== 1. Zero-Byte-on-Import & Layer 1 Freestanding Purity ==="
cat > "$TMP/import_only.asm" <<'EOF'
import "std/display/edid.hydro" as edid
import "std/display/dpcd.hydro" as dpcd
import "std/usb/desc.hydro" as usb_desc
import "std/usb/xhci.hydro" as xhci
import "std/usb/hid.hydro" as hid
EOF

for abi in sysv_x64 aapcs64 darwin_a64; do
	"$SAPPHIRE" build --target "$abi" "$TMP/import_only.asm" -o "$TMP/imp_${abi}.bin"
	sz=$(wc -c < "$TMP/imp_${abi}.bin")
	if [ "$sz" -ne 0 ]; then
		echo "FAIL: import-only emitted $sz bytes on $abi (expected 0)"
		exit 1
	fi
done

for m in "${MODULES[@]}"; do
	if grep -vE '^[[:space:]]*//' "$m" | grep -qE '\b(svc|syscall|sys_trap|import)\b'; then
		echo "FAIL: $m contains OS import or svc/syscall/sys_trap"
		exit 1
	fi
	if grep -vE '^[[:space:]]*//' "$m" | grep -q 'abi\.s5'; then
		echo "FAIL: $m touches abi.s5 (violates pin-safety)"
		exit 1
	fi
done
echo "PASS: 0-byte import on sysv_x64/aapcs64/darwin_a64; 100% Layer 0/1 freestanding & pin-safe."

echo "=== 2. Direct Per-Module --no-simd --contracts --lint --fmt --pin-safe Check ==="
for m in "${MODULES[@]}"; do
	out=$("$SAPPHIRE" check --target sysv_x64,aapcs64,darwin_a64 --no-simd --contracts --lint --fmt --pin-safe "$m" 2>&1)
	if [ "$(printf '%s\n' "$out" | grep -c '0 violated, 0 unproven, 0 findings')" -ne 3 ]; then
		printf '%s\n' "$out"
		echo "FAIL: direct check failed on $m"
		exit 1
	fi
done
echo "PASS: all 5 modules passed direct --no-simd --contracts --lint --fmt --pin-safe with 0 findings on all 3 targets."

echo "=== 3. Combined Pin-Safe Contract Proofs Across All 5 Modules ==="
cat > "$TMP/check_all.asm" <<'EOF'
pin rt @ sysv_x64:r15, aapcs64:x28, darwin_a64:x28

import "std/display/edid.hydro" as edid
import "std/display/dpcd.hydro" as dpcd
import "std/usb/desc.hydro" as usb_desc
import "std/usb/xhci.hydro" as xhci
import "std/usb/hid.hydro" as hid

org 0x400000

emit edid.rodata
emit hid.rodata
emit edid.text
emit dpcd.text
emit usb_desc.text
emit xhci.text
emit hid.text
EOF

check_out=$("$SAPPHIRE" check --target sysv_x64,aapcs64,darwin_a64 --no-simd --contracts --lint --fmt "$TMP/check_all.asm" 2>&1)
echo "$check_out"
# Contracts: edid (15) + dpcd (4) + desc (3) + xhci (4) + hid (5) = 31
if [ "$(printf '%s\n' "$check_out" | grep -c '^# check summary: 31 proven, 0 violated, 0 unproven, 0 findings')" -ne 3 ]; then
	echo "FAIL: expected '31 proven, 0 violated, 0 unproven, 0 findings' on all 3 targets"
	exit 1
fi
echo "PASS: 31/31 contracts PROVEN (93/93 across 3 targets) with 0 violated, 0 unproven, 0 findings!"

if [ -x "$HYDRO" ]; then
	echo "=== 4. Hydro FFI Check Importing All 5 Modules ==="
	cat > "$TMP/check_hydro.hydro" <<'EOF'
import "std/display/edid.hydro" as edid
import "std/display/dpcd.hydro" as dpcd
import "std/usb/desc.hydro" as usb_desc
import "std/usb/xhci.hydro" as xhci
import "std/usb/hid.hydro" as hid

region text
export function check_ffi(
	buf: *const u8,
	out4: *u8,
	info: *edid.EdidInfo,
	modes: *edid.EdidMode,
	it: *usb_desc.DescIter,
	trb: *const xhci.Trb
): u32
	local ok_blk: bool = edid.verify_block(buf)
	local ok_edid: bool = edid.parse(buf, 128, info, modes, 16)
	local ok_cvt: bool = edid.cvt_rb(1920, 1080, 60, modes)
	local hdr_len: usize = dpcd.aux_encode_hdr(9, 0x202, 6, out4)
	local rate: u32 = dpcd.link_rate_kbps(0x14)
	local cr: bool = dpcd.cr_done(0x11, 0x11, 4)
	local eq: bool = dpcd.eq_done(0x77, 0x77, 1, 4)
	local ok_it: bool = usb_desc.iter_init(it, buf, 40)
	local tt: u8 = xhci.trb_type(trb)
	local tc: bool = xhci.trb_cycle(trb)
	local cc: u8 = xhci.trb_cc(trb)
	local sid: u8 = xhci.trb_slot_id(trb)
	local uval: u64 = hid.extract_field_u64(buf, 8, 0, 8)
	local ival: i64 = hid.extract_field_i64(buf, 8, 8, 8)
	local ev: u16 = hid.usage_to_evdev(4)
	if ok_blk and ok_edid and ok_cvt and cr and eq and ok_it and tc then
		return rate + (hdr_len as u32) + (tt as u32) + (cc as u32) + (sid as u32) + (uval as u32) + (ival as u32) + (ev as u32)
	end
	return 0
end
end
EOF
	"$HYDRO" check "$TMP/check_hydro.hydro"
	echo "PASS: ./hydro check succeeded importing & type-checking all 5 modules!"
fi

echo "=== 5. Dual-Arch Runtime Vector & Negative Bounds Test Suite ==="
cat > "$TMP/runtime_test.asm" <<'EOF'
pin rt @ sysv_x64:r15, aapcs64:x28

import "std/elf64_exe.asm" as elf_exe
import "std/abi/linux.asm" as lsys
import "std/display/edid.hydro" as edid
import "std/display/dpcd.hydro" as dpcd
import "std/usb/desc.hydro" as usb_desc
import "std/usb/xhci.hydro" as xhci
import "std/usb/hid.hydro" as hid

org 0x400000

emit elf_exe.wx(entry=_start, text_end=text_end, mem_end=mem_end)

emit edid.rodata
emit hid.rodata

// ---- Test Vectors ----
align 8
// 1. 1920x1080@60 eDP Block 0 (AUO B140HAN01.3, 128B)
v_edid_edp:
	byte 0x00, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0x00, 0x06, 0xAF, 0xED, 0x21, 0x78, 0x56, 0x34, 0x12
	byte 0x01, 0x22, 0x01, 0x04, 0xA5, 0x1F, 0x11, 0x78, 0x02, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00
	byte 0x00, 0x00, 0x00, 0x20, 0x00, 0x00, 0x81, 0xC0, 0x01, 0x01, 0x01, 0x01, 0x01, 0x01, 0x01, 0x01
	byte 0x01, 0x01, 0x01, 0x01, 0x01, 0x01, 0x2E, 0x36, 0x80, 0xA0, 0x70, 0x38, 0x1F, 0x40, 0x30, 0x20
	byte 0x35, 0x00, 0x35, 0xAE, 0x10, 0x00, 0x00, 0x1A, 0x00, 0x00, 0x00, 0xFC, 0x00, 0x42, 0x31, 0x34
	byte 0x30, 0x48, 0x41, 0x4E, 0x30, 0x31, 0x2E, 0x33, 0x0A, 0x20, 0x00, 0x00, 0x00, 0xFF, 0x00, 0x53
	byte 0x4E, 0x30, 0x30, 0x31, 0x32, 0x33, 0x34, 0x0A, 0x20, 0x20, 0x20, 0x20, 0x00, 0x00, 0x00, 0x10
	byte 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x32

// 2. 256B EDID with CEA-861 Extension (VIC 97 4K60, native VIC 16, Colorimetry, HDR Static Metadata)
v_edid_cea256:
	byte 0x00, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0x00, 0x06, 0xAF, 0xED, 0x21, 0x78, 0x56, 0x34, 0x12
	byte 0x01, 0x22, 0x01, 0x04, 0xA5, 0x1F, 0x11, 0x78, 0x02, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00
	byte 0x00, 0x00, 0x00, 0x20, 0x00, 0x00, 0x81, 0xC0, 0x01, 0x01, 0x01, 0x01, 0x01, 0x01, 0x01, 0x01
	byte 0x01, 0x01, 0x01, 0x01, 0x01, 0x01, 0x2E, 0x36, 0x80, 0xA0, 0x70, 0x38, 0x1F, 0x40, 0x30, 0x20
	byte 0x35, 0x00, 0x35, 0xAE, 0x10, 0x00, 0x00, 0x1A, 0x00, 0x00, 0x00, 0xFC, 0x00, 0x42, 0x31, 0x34
	byte 0x30, 0x48, 0x41, 0x4E, 0x30, 0x31, 0x2E, 0x33, 0x0A, 0x20, 0x00, 0x00, 0x00, 0xFF, 0x00, 0x53
	byte 0x4E, 0x30, 0x30, 0x31, 0x32, 0x33, 0x34, 0x0A, 0x20, 0x20, 0x20, 0x20, 0x00, 0x00, 0x00, 0x10
	byte 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x01, 0x31
	byte 0x02, 0x03, 0x11, 0x00, 0x42, 0x61, 0x90, 0xE3, 0x05, 0xC0, 0x00, 0xE5, 0x06, 0x0E, 0x01, 0x78
	byte 0x50, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00
	byte 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00
	byte 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00
	byte 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00
	byte 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00
	byte 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00
	byte 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x4D

// 3. 256B EDID with DisplayID 2.0 Extension (Type VII 3840x2160@120 + Type VIII DMT 0x52)
v_edid_did256:
	byte 0x00, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0x00, 0x06, 0xAF, 0xED, 0x21, 0x78, 0x56, 0x34, 0x12
	byte 0x01, 0x22, 0x01, 0x04, 0xA5, 0x1F, 0x11, 0x78, 0x02, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00
	byte 0x00, 0x00, 0x00, 0x20, 0x00, 0x00, 0x81, 0xC0, 0x01, 0x01, 0x01, 0x01, 0x01, 0x01, 0x01, 0x01
	byte 0x01, 0x01, 0x01, 0x01, 0x01, 0x01, 0x2E, 0x36, 0x80, 0xA0, 0x70, 0x38, 0x1F, 0x40, 0x30, 0x20
	byte 0x35, 0x00, 0x35, 0xAE, 0x10, 0x00, 0x00, 0x1A, 0x00, 0x00, 0x00, 0xFC, 0x00, 0x42, 0x31, 0x34
	byte 0x30, 0x48, 0x41, 0x4E, 0x30, 0x31, 0x2E, 0x33, 0x0A, 0x20, 0x00, 0x00, 0x00, 0xFF, 0x00, 0x53
	byte 0x4E, 0x30, 0x30, 0x31, 0x32, 0x33, 0x34, 0x0A, 0x20, 0x20, 0x20, 0x20, 0x00, 0x00, 0x00, 0x10
	byte 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x01, 0x31
	byte 0x70, 0x20, 0x1B, 0x00, 0x00, 0x22, 0x00, 0x14, 0x5F, 0x0D, 0x10, 0x80, 0xFF, 0x0E, 0x4F, 0x00
	byte 0x07, 0x80, 0x1F, 0x00, 0x6F, 0x08, 0x47, 0x00, 0x39, 0x00, 0x07, 0x00, 0x23, 0x00, 0x01, 0x52
	byte 0x1D, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00
	byte 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00
	byte 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00
	byte 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00
	byte 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00
	byte 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x90

// 4. Bad Checksum EDID (byte 127 flipped)
v_edid_bad_chk:
	byte 0x00, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0x00, 0x06, 0xAF, 0xED, 0x21, 0x78, 0x56, 0x34, 0x12
	byte 0x01, 0x22, 0x01, 0x04, 0xA5, 0x1F, 0x11, 0x78, 0x02, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00
	byte 0x00, 0x00, 0x00, 0x20, 0x00, 0x00, 0x81, 0xC0, 0x01, 0x01, 0x01, 0x01, 0x01, 0x01, 0x01, 0x01
	byte 0x01, 0x01, 0x01, 0x01, 0x01, 0x01, 0x2E, 0x36, 0x80, 0xA0, 0x70, 0x38, 0x1F, 0x40, 0x30, 0x20
	byte 0x35, 0x00, 0x35, 0xAE, 0x10, 0x00, 0x00, 0x1A, 0x00, 0x00, 0x00, 0xFC, 0x00, 0x42, 0x31, 0x34
	byte 0x30, 0x48, 0x41, 0x4E, 0x30, 0x31, 0x2E, 0x33, 0x0A, 0x20, 0x00, 0x00, 0x00, 0xFF, 0x00, 0x53
	byte 0x4E, 0x30, 0x30, 0x31, 0x32, 0x33, 0x34, 0x0A, 0x20, 0x20, 0x20, 0x20, 0x00, 0x00, 0x00, 0x10
	byte 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x33

// 5. USB Descriptor Chain (40B: Config 9 + Iface 9 + HID 9 + Ep 7 + SSEpComp 6)
v_usb_chain:
	byte 9, 2, 40, 0, 1, 1, 0, 0xA0, 50
	byte 9, 4, 0, 0, 1, 3, 1, 1, 0
	byte 9, 0x21, 0x11, 0x01, 0, 1, 0x22, 63, 0
	byte 7, 5, 0x81, 3, 8, 0, 10
	byte 6, 48, 0, 0, 8, 0

v_usb_bad_zero: byte 0, 4, 0, 0
v_usb_bad_one:  byte 1, 4, 0, 0
v_usb_trunc:    byte 9, 2, 40, 0, 1

// 6. Standard USB HID 1.11 Boot Keyboard Report Descriptor (63B)
v_hid_kbd:
	byte 0x05, 0x01, 0x09, 0x06, 0xA1, 0x01
	byte 0x05, 0x07, 0x19, 0xE0, 0x29, 0xE7, 0x15, 0x00, 0x25, 0x01, 0x75, 0x01, 0x95, 0x08, 0x81, 0x02
	byte 0x95, 0x01, 0x75, 0x08, 0x81, 0x01
	byte 0x95, 0x05, 0x75, 0x01, 0x05, 0x08, 0x19, 0x01, 0x29, 0x05, 0x91, 0x02
	byte 0x95, 0x01, 0x75, 0x03, 0x91, 0x01
	byte 0x95, 0x06, 0x75, 0x08, 0x15, 0x00, 0x25, 0x65, 0x05, 0x07, 0x19, 0x00, 0x29, 0x65, 0x81, 0x00
	byte 0xC0

// 7. Standard USB HID 1.11 Boot Mouse Report Descriptor (52B, signed dx/dy/wheel -127..127)
v_hid_mouse:
	byte 0x05, 0x01, 0x09, 0x02, 0xA1, 0x01, 0x09, 0x01, 0xA1, 0x00
	byte 0x05, 0x09, 0x19, 0x01, 0x29, 0x03, 0x15, 0x00, 0x25, 0x01, 0x95, 0x03, 0x75, 0x01, 0x81, 0x02
	byte 0x95, 0x01, 0x75, 0x05, 0x81, 0x01
	byte 0x05, 0x01, 0x09, 0x30, 0x09, 0x31, 0x09, 0x38, 0x15, 0x81, 0x25, 0x7F, 0x75, 0x08, 0x95, 0x03, 0x81, 0x06
	byte 0xC0, 0xC0

v_mouse_rep:
	byte 0x05, 0xFB, 0x81, 0xFF

// 12-bit signed test: bits 0..3 = 0x5, bits 4..15 = 0xFFF (-1 in 12-bit signed) -> bytes [0xF5, 0xFF]
v_bits12_rep:
	byte 0xF5, 0xFF

// 8. Composite Report-ID + Push/Pop + Long Item + NKRO (42B)
v_hid_comp:
	byte 0x05, 0x07, 0x85, 0x01, 0x75, 0x01, 0x95, 0x78, 0x19, 0x00, 0x29, 0x77, 0x81, 0x02
	byte 0xA4 // Push
	byte 0x05, 0x0C, 0x85, 0x02, 0x75, 0x10, 0x95, 0x01, 0x09, 0xE9, 0x81, 0x00
	byte 0xFE, 0x02, 0x01, 0xAA, 0xBB // Long item (vendor, 2 data bytes)
	byte 0xB4 // Pop (restores page=0x07, report_id=1, size=1, count=120)
	byte 0x95, 0x08, 0x81, 0x02 // Report ID 1, bit_off=120, size=1, count=8

v_hid_unbal_push:
	byte 0xA4, 0x05, 0x01

v_hid_trunc_long:
	byte 0xFE, 0x05, 0x01, 0xAA

emit edid.text
emit dpcd.text
emit usb_desc.text
emit xhci.text
emit hid.text

align 16
_fail:
	do
		let code @ abi.arg0
		sys_trap lsys.SYS_EXIT
	end

align 16
_start:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4
		let res @ abi.ret0
		let t @ abi.s0, u @ abi.s1, v @ abi.s2
		frame save abi.lr, abi.s0, abi.s1, abi.s2, locals(info: u8[96], modes: u8[512], out4: u8[8], it: u8[24], tmp_u8: u8[8], tmp_ptr: u64, trb: u8[16], fields: u8[768], fcnt: u64), align 16
			// ---- Test 1: EDID eDP 1920x1080@60 ----
			addr.near @a0, v_edid_edp
			invoke edid.verify_block
			if res ~= 1 then
				a0 = 1
				goto _fail
			end
			addr.near @a0, v_edid_edp
			a1 = 128
			addr_stack @a2, frame.info
			addr_stack @a3, frame.modes
			a4 = 16
			invoke edid.parse
			if res ~= 1 then
				a0 = 2
				goto _fail
			end
			addr_stack @t, frame.info
			u = mem8[t + edid.EdidInfo.valid]
			if u ~= 1 then
				a0 = 3
				goto _fail
			end
			// PNP "AUO"
			u = mem8[t + edid.EdidInfo.mfg_id]
			if u ~= 65 then
				a0 = 4
				goto _fail
			end
			u = mem8[t + edid.EdidInfo.mfg_id + 1]
			if u ~= 85 then
				a0 = 5
				goto _fail
			end
			u = mem8[t + edid.EdidInfo.mfg_id + 2]
			if u ~= 79 then
				a0 = 6
				goto _fail
			end
			u = mem16[t + edid.EdidInfo.product_code]
			movi @v, 0x21ED
			if u ~= v then
				a0 = 7
				goto _fail
			end
			u = mem8[t + edid.EdidInfo.bpc]
			if u ~= 8 then
				a0 = 8
				goto _fail
			end
			u = mem16[t + edid.EdidInfo.width_mm]
			if u ~= 309 then
				a0 = 9
				goto _fail
			end
			u = mem16[t + edid.EdidInfo.height_mm]
			if u ~= 174 then
				a0 = 10
				goto _fail
			end
			// Monitor name "B140HAN01.3"
			u = mem8[t + edid.EdidInfo.name]
			if u ~= 66 then
				a0 = 11
				goto _fail
			end
			u = mem8[t + edid.EdidInfo.name + 11]
			if u ~= 0 then
				a0 = 12
				goto _fail
			end
			// Preferred mode 1920x1080, pclk 138700
			u = mem16[t + edid.EdidInfo.pref_mode + edid.EdidMode.width]
			if u ~= 1920 then
				a0 = 13
				goto _fail
			end
			u = mem16[t + edid.EdidInfo.pref_mode + edid.EdidMode.height]
			if u ~= 1080 then
				a0 = 14
				goto _fail
			end
			u:32 = mem32[t + edid.EdidInfo.pref_mode + edid.EdidMode.pixel_clock_khz]
			movi @v, 138700
			if u ~= v then
				a0 = 15
				goto _fail
			end
			u:32 = mem32[t + edid.EdidInfo.mode_count]
			if u <u 3 then
				a0 = 16
				goto _fail
			end

			// ---- Test 2: EDID CEA-861 + HDR Static Metadata ----
			addr.near @a0, v_edid_cea256
			a1 = 256
			addr_stack @a2, frame.info
			addr_stack @a3, frame.modes
			a4 = 16
			invoke edid.parse
			if res ~= 1 then
				a0 = 17
				goto _fail
			end
			addr_stack @t, frame.info
			u = mem8[t + edid.EdidInfo.has_hdr_static]
			if u ~= 1 then
				a0 = 18
				goto _fail
			end
			u = mem8[t + edid.EdidInfo.hdr_eotf_mask]
			if u ~= 0x0E then
				a0 = 19
				goto _fail
			end
			u = mem8[t + edid.EdidInfo.max_cll]
			if u ~= 120 then
				a0 = 20
				goto _fail
			end
			u = mem8[t + edid.EdidInfo.max_fall]
			if u ~= 80 then
				a0 = 21
				goto _fail
			end
			u = mem16[t + edid.EdidInfo.colorimetry_mask]
			if u ~= 0x00C0 then
				a0 = 22
				goto _fail
			end
			// Mode index 3 should be VIC 97 (3840x2160@60)
			addr_stack @t, frame.modes
			u = mem16[t + 84 + edid.EdidMode.width]
			if u ~= 3840 then
				a0 = 23
				goto _fail
			end
			u = mem16[t + 84 + edid.EdidMode.height]
			if u ~= 2160 then
				a0 = 24
				goto _fail
			end

			// ---- Test 3: EDID DisplayID 2.0 (Type VII + Type VIII) ----
			addr.near @a0, v_edid_did256
			a1 = 256
			addr_stack @a2, frame.info
			addr_stack @a3, frame.modes
			a4 = 16
			invoke edid.parse
			if res ~= 1 then
				a0 = 25
				goto _fail
			end
			// Mode index 3 = Type VII 3840x2160, pclk=1052000; Mode index 4 = Type VIII DMT 1920x1080
			addr_stack @t, frame.modes
			u = mem16[t + 84 + edid.EdidMode.width]
			if u ~= 3840 then
				a0 = 26
				goto _fail
			end
			u:32 = mem32[t + 84 + edid.EdidMode.pixel_clock_khz]
			movi @v, 1052000
			if u ~= v then
				a0 = 27
				goto _fail
			end
			u = mem16[t + 112 + edid.EdidMode.width]
			if u ~= 1920 then
				a0 = 28
				goto _fail
			end

			// ---- Test 4: Bad Checksum & Truncated EDID ----
			addr.near @a0, v_edid_bad_chk
			invoke edid.verify_block
			if res ~= 0 then
				a0 = 29
				goto _fail
			end
			addr.near @a0, v_edid_bad_chk
			a1 = 128
			addr_stack @a2, frame.info
			addr_stack @a3, frame.modes
			a4 = 16
			invoke edid.parse
			if res ~= 0 then
				a0 = 30
				goto _fail
			end
			addr.near @a0, v_edid_edp
			a1 = 64
			addr_stack @a2, frame.info
			addr_stack @a3, frame.modes
			a4 = 16
			invoke edid.parse
			if res ~= 0 then
				a0 = 31
				goto _fail
			end

			// ---- Test 5: CVT-RB 1920x1080@60 & 2560x1440@60 ----
			a0 = 1920
			a1 = 1080
			a2 = 60
			addr_stack @a3, frame.modes
			invoke edid.cvt_rb
			if res ~= 1 then
				a0 = 32
				goto _fail
			end
			addr_stack @t, frame.modes
			u = mem16[t + edid.EdidMode.h_total]
			if u ~= 2000 then
				a0 = 33
				goto _fail
			end
			u = mem16[t + edid.EdidMode.v_total]
			if u ~= 1111 then
				a0 = 34
				goto _fail
			end
			u:32 = mem32[t + edid.EdidMode.pixel_clock_khz]
			movi @v, 133320
			if u ~= v then
				a0 = 35
				goto _fail
			end
			a0 = 2560
			a1 = 1440
			a2 = 60
			addr_stack @a3, frame.modes
			invoke edid.cvt_rb
			if res ~= 1 then
				a0 = 36
				goto _fail
			end
			addr_stack @t, frame.modes
			u:32 = mem32[t + edid.EdidMode.pixel_clock_khz]
			movi @v, 234590
			if u ~= v then
				a0 = 37
				goto _fail
			end

			// ---- Test 6: DPCD AUX Header & Link Training ----
			a0 = dpcd.AUX_NATIVE_READ
			a1 = 0x202
			a2 = 6
			addr_stack @a3, frame.out4
			invoke dpcd.aux_encode_hdr
			if res ~= 4 then
				a0 = 38
				goto _fail
			end
			addr_stack @t, frame.out4
			u = mem8[t + 0]
			if u ~= 0x90 then
				a0 = 39
				goto _fail
			end
			u = mem8[t + 3]
			if u ~= 5 then
				a0 = 40
				goto _fail
			end
			a0 = dpcd.AUX_NATIVE_READ
			a1 = 0x202
			a2 = 17
			addr_stack @a3, frame.out4
			invoke dpcd.aux_encode_hdr
			if res ~= 0 then
				a0 = 41
				goto _fail
			end
			a0 = dpcd.RATE_HBR3
			invoke dpcd.link_rate_kbps
			movi @v, 8100000
			if res ~= v then
				a0 = 42
				goto _fail
			end
			a0 = 0x11
			a1 = 0x11
			a2 = 4
			invoke dpcd.cr_done
			if res ~= 1 then
				a0 = 43
				goto _fail
			end
			a0 = 0x77
			a1 = 0x77
			a2 = 1
			a3 = 4
			invoke dpcd.eq_done
			if res ~= 1 then
				a0 = 44
				goto _fail
			end
			a0 = 0x77
			a1 = 0x77
			a2 = 0
			a3 = 4
			invoke dpcd.eq_done
			if res ~= 0 then
				a0 = 45
				goto _fail
			end

			// ---- Test 7: USB Descriptor Iterator & Malformed Rejection ----
			addr_stack @a0, frame.it
			addr.near @a1, v_usb_chain
			a2 = 40
			invoke usb_desc.iter_init
			if res ~= 1 then
				a0 = 46
				goto _fail
			end
			t = 0
			while t <u 5 do
				addr_stack @a0, frame.it
				addr_stack @a1, frame.tmp_u8
				addr_stack @a2, frame.tmp_ptr
				addr_stack @a3, frame.out4
				invoke usb_desc.iter_next
				if res ~= 1 then
					a0 = 47
					goto _fail
				end
				t += 1
			end
			addr_stack @a0, frame.it
			addr_stack @a1, frame.tmp_u8
			addr_stack @a2, frame.tmp_ptr
			addr_stack @a3, frame.out4
			invoke usb_desc.iter_next
			if res ~= 0 then
				a0 = 48
				goto _fail
			end
			// find_next for DESC_SS_EP_COMP (48)
			addr_stack @a0, frame.it
			addr.near @a1, v_usb_chain
			a2 = 40
			invoke usb_desc.iter_init
			addr_stack @a0, frame.it
			a1 = usb_desc.DESC_SS_EP_COMP
			addr_stack @a2, frame.tmp_ptr
			addr_stack @a3, frame.out4
			invoke usb_desc.find_next
			if res ~= 1 then
				a0 = 49
				goto _fail
			end
			addr_stack @t, frame.out4
			u = mem8[t + 0]
			if u ~= 6 then
				a0 = 50
				goto _fail
			end
			// Malformed bLength=0, bLength=1, truncated -> -1
			addr_stack @a0, frame.it
			addr.near @a1, v_usb_bad_zero
			a2 = 4
			invoke usb_desc.iter_init
			addr_stack @a0, frame.it
			a1 = 0
			a2 = 0
			a3 = 0
			invoke usb_desc.iter_next
			v = -1
			if res ~= v then
				a0 = 51
				goto _fail
			end
			addr_stack @a0, frame.it
			addr.near @a1, v_usb_bad_one
			a2 = 4
			invoke usb_desc.iter_init
			addr_stack @a0, frame.it
			a1 = 0
			a2 = 0
			a3 = 0
			invoke usb_desc.iter_next
			v = -1
			if res ~= v then
				a0 = 52
				goto _fail
			end
			addr_stack @a0, frame.it
			addr.near @a1, v_usb_trunc
			a2 = 5
			invoke usb_desc.iter_init
			addr_stack @a0, frame.it
			a1 = 0
			a2 = 0
			a3 = 0
			invoke usb_desc.iter_next
			v = -1
			if res ~= v then
				a0 = 53
				goto _fail
			end

			// ---- Test 8: xHCI TRB Helpers ----
			addr_stack @t, frame.trb
			// status: CC_SUCCESS(1) << 24 = 0x01000000
			movi @u, 0x01000000
			mem32[t + xhci.Trb.status] = u
			// control: slot_id=5 (0x05000000) | TRB_CMD_COMP_EVT(33)<<10 (0x8400) | cycle=1
			movi @u, 0x05008401
			mem32[t + xhci.Trb.control] = u
			a0 := t
			invoke xhci.trb_type
			if res ~= xhci.TRB_CMD_COMP_EVT then
				a0 = 54
				goto _fail
			end
			a0 := t
			invoke xhci.trb_cycle
			if res ~= 1 then
				a0 = 55
				goto _fail
			end
			a0 := t
			invoke xhci.trb_cc
			if res ~= xhci.CC_SUCCESS then
				a0 = 56
				goto _fail
			end
			a0 := t
			invoke xhci.trb_slot_id
			if res ~= 5 then
				a0 = 57
				goto _fail
			end

			// ---- Test 9: HID Boot Keyboard, Boot Mouse, Composite Push/Pop & Evdev ----
			addr.near @a0, v_hid_kbd
			a1 = 63
			addr_stack @a2, frame.fields
			a3 = 16
			addr_stack @a4, frame.fcnt
			invoke hid.parse_report_desc
			if res ~= 1 then
				a0 = 58
				goto _fail
			end
			u = mem64[stack + frame.fcnt]
			if u ~= 5 then
				a0 = 59
				goto _fail
			end
			addr_stack @t, frame.fields
			// Field 0: Input modifiers usage_min=0xE0, usage_max=0xE7, bit_offset=0, count=8
			u:32 = mem32[t + hid.HidField.usage_min]
			if u ~= 0xE0 then
				a0 = 60
				goto _fail
			end
			u:32 = mem32[t + hid.HidField.usage_max]
			if u ~= 0xE7 then
				a0 = 61
				goto _fail
			end
			// Field 4 (offset 4*48=192): Input key array bit_offset=16, bit_size=8, report_count=6
			u:32 = mem32[t + 192 + hid.HidField.bit_offset]
			if u ~= 16 then
				a0 = 62
				goto _fail
			end

			// Boot Mouse signed logical_min (-127) and signed extraction
			addr.near @a0, v_hid_mouse
			a1 = 52
			addr_stack @a2, frame.fields
			a3 = 16
			addr_stack @a4, frame.fcnt
			invoke hid.parse_report_desc
			if res ~= 1 then
				a0 = 63
				goto _fail
			end
			addr_stack @t, frame.fields
			// Field 2 (offset 96): X/Y/Wheel logical_min == -127
			u:32 = mem32[t + 96 + hid.HidField.logical_min]
			u = sext32(u)
			v = -127
			if u ~= v then
				a0 = 64
				goto _fail
			end
			// Extract signed dx=-5 (bit_off=8, bit_size=8) and dy=-127 (bit_off=16, bit_size=8)
			addr.near @a0, v_mouse_rep
			a1 = 4
			a2 = 8
			a3 = 8
			invoke hid.extract_field_i64
			v = -5
			if res ~= v then
				a0 = 65
				goto _fail
			end
			addr.near @a0, v_mouse_rep
			a1 = 4
			a2 = 16
			a3 = 8
			invoke hid.extract_field_i64
			v = -127
			if res ~= v then
				a0 = 66
				goto _fail
			end
			// Extract unaligned 12-bit signed -1 at bit_off=4
			addr.near @a0, v_bits12_rep
			a1 = 2
			a2 = 4
			a3 = 12
			invoke hid.extract_field_i64
			v = -1
			if res ~= v then
				a0 = 67
				goto _fail
			end

			// Composite Report-ID + Push/Pop + Long Item
			addr.near @a0, v_hid_comp
			a1 = 37
			addr_stack @a2, frame.fields
			a3 = 16
			addr_stack @a4, frame.fcnt
			invoke hid.parse_report_desc
			if res ~= 1 then
				a0 = 68
				goto _fail
			end
			u = mem64[stack + frame.fcnt]
			if u ~= 3 then
				a0 = 69
				goto _fail
			end
			addr_stack @t, frame.fields
			// Field 1 (offset 48): report_id=2, bit_offset=0, usage_page=0x0C
			u = mem8[t + 48 + hid.HidField.report_id]
			if u ~= 2 then
				a0 = 70
				goto _fail
			end
			u:32 = mem32[t + 48 + hid.HidField.bit_offset]
			if u ~= 0 then
				a0 = 71
				goto _fail
			end
			// Field 2 (offset 96): popped report_id=1, bit_offset=120, usage_page=0x07
			u = mem8[t + 96 + hid.HidField.report_id]
			if u ~= 1 then
				a0 = 72
				goto _fail
			end
			u:32 = mem32[t + 96 + hid.HidField.bit_offset]
			if u ~= 120 then
				a0 = 73
				goto _fail
			end
			u = mem16[t + 96 + hid.HidField.usage_page]
			if u ~= 7 then
				a0 = 74
				goto _fail
			end

			// Negative HID: unbalanced Push & truncated Long Item
			addr.near @a0, v_hid_unbal_push
			a1 = 3
			addr_stack @a2, frame.fields
			a3 = 16
			addr_stack @a4, frame.fcnt
			invoke hid.parse_report_desc
			if res ~= 0 then
				a0 = 75
				goto _fail
			end
			addr.near @a0, v_hid_trunc_long
			a1 = 4
			addr_stack @a2, frame.fields
			a3 = 16
			addr_stack @a4, frame.fcnt
			invoke hid.parse_report_desc
			if res ~= 0 then
				a0 = 76
				goto _fail
			end

			// Evdev keycode mapping
			a0 = 0x04 // A -> 30
			invoke hid.usage_to_evdev
			if res ~= 30 then
				a0 = 77
				goto _fail
			end
			a0 = 0x28 // Enter -> 28
			invoke hid.usage_to_evdev
			if res ~= 28 then
				a0 = 78
				goto _fail
			end
			a0 = 0xE0 // LCtrl -> 29
			invoke hid.usage_to_evdev
			if res ~= 29 then
				a0 = 79
				goto _fail
			end
			a0 = 0xE7 // RMeta -> 126
			invoke hid.usage_to_evdev
			if res ~= 126 then
				a0 = 80
				goto _fail
			end
			a0 = 0xFF // Out of range -> 0
			invoke hid.usage_to_evdev
			if res ~= 0 then
				a0 = 81
				goto _fail
			end
		end
		a0 = 0
		sys_trap lsys.SYS_EXIT
	end

text_end:
align 0x1000
mem_end:
EOF

"$SAPPHIRE" build --target sysv_x64 "$TMP/runtime_test.asm" -o "$TMP/test_x64"
chmod +x "$TMP/test_x64"
run_x64 "$TMP/test_x64"
echo "PASS: sysv_x64 runtime test suite passed (all 81 assertions)."

"$SAPPHIRE" build --target aapcs64 "$TMP/runtime_test.asm" -o "$TMP/test_a64"
chmod +x "$TMP/test_a64"
run_a64 "$TMP/test_a64"
echo "PASS: aapcs64 (qemu-aarch64) runtime test suite passed (all 81 assertions)."

echo "ALL DISPLAY & USB TESTS PASSED!"
