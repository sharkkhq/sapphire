#!/usr/bin/env bash
# tests/test_std_usb_ext.sh — Dual-Arch Verification Suite for Issue #117
# Modules: std/usb/msc.hydro, std/usb/hub.hydro, std/usb/xhci.hydro (xECP extensions)
set -euo pipefail
source "$(dirname "$0")/test_common.sh"
ulimit -c 0 2>/dev/null || true

SAPPHIRE="${SAPPHIRE:-./sapphire}"
HYDRO="${HYDRO:-./hydro}"
TMP="$(mktemp -d /tmp/opencode/test_std_usb_ext.XXXXXX 2>/dev/null || mktemp -d /tmp/test_std_usb_ext.XXXXXX)"
trap 'rm -rf "$TMP"' EXIT

MODULES=(
	std/usb/msc.hydro
	std/usb/hub.hydro
	std/usb/xhci.hydro
)

echo "=== 1. Zero-Byte-on-Import & Layer 1 Freestanding Purity ==="
cat > "$TMP/import_only.asm" <<'EOF'
import "std/usb/msc.hydro" as msc
import "std/usb/hub.hydro" as hub
import "std/usb/xhci.hydro" as xhci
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
	if grep -vE '^[[:space:]]*//' "$m" | grep -qE '\b(svc|syscall|sys_trap)\b'; then
		echo "FAIL: $m contains svc/syscall/sys_trap"
		exit 1
	fi
	if grep -vE '^[[:space:]]*//' "$m" | grep -qE 'import[[:space:]]+"std/os/'; then
		echo "FAIL: $m imports std/os/"
		exit 1
	fi
	if grep -vE '^[[:space:]]*//' "$m" | grep -q 'abi\.s5'; then
		echo "FAIL: $m touches abi.s5 (violates pin-safety)"
		exit 1
	fi
done
echo "PASS: 0-byte import on sysv_x64/aapcs64/darwin_a64; 100% Layer 1 freestanding & pin-safe."

echo "=== 2. Direct Per-Module --no-simd --contracts --lint --fmt --pin-safe Check ==="
for m in "${MODULES[@]}"; do
	out=$("$SAPPHIRE" check --target sysv_x64,aapcs64,darwin_a64 --no-simd --contracts --lint --fmt --pin-safe "$m" 2>&1)
	if [ "$(printf '%s\n' "$out" | grep -c '0 violated, 0 unproven, 0 findings')" -ne 3 ]; then
		printf '%s\n' "$out"
		echo "FAIL: direct check failed on $m"
		exit 1
	fi
done
echo "PASS: all 3 modules passed direct --no-simd --contracts --lint --fmt --pin-safe with 0 findings on all 3 targets."

echo "=== 3. Combined Pin-Safe Contract Proofs Across msc, hub & xhci ==="
cat > "$TMP/check_all.asm" <<'EOF'
pin rt @ sysv_x64:r15, aapcs64:x28, darwin_a64:x28

import "std/usb/msc.hydro" as msc
import "std/usb/hub.hydro" as hub
import "std/usb/xhci.hydro" as xhci

org 0x400000

emit msc.text
emit hub.text
emit xhci.text
EOF

check_out=$("$SAPPHIRE" check --target sysv_x64,aapcs64,darwin_a64 --no-simd --contracts --lint --fmt "$TMP/check_all.asm" 2>&1)
echo "$check_out"
# Contracts: msc (8) + hub (5) + xhci (4) = 17
if [ "$(printf '%s\n' "$check_out" | grep -c '17 proven, 0 violated, 0 unproven, 0 findings')" -ne 3 ]; then
	echo "FAIL: expected '17 proven, 0 violated, 0 unproven, 0 findings' on all 3 targets"
	exit 1
fi
echo "PASS: 17/17 contracts PROVEN (51/51 across 3 targets) with 0 violated, 0 unproven, 0 findings!"

if [ -x "$HYDRO" ]; then
	echo "=== 4. Hydro FFI Check Importing msc, hub & xhci ==="
	cat > "$TMP/check_hydro.hydro" <<'EOF'
import "std/usb/desc.hydro" as desc
import "std/usb/msc.hydro" as msc
import "std/usb/hub.hydro" as hub
import "std/usb/xhci.hydro" as xhci

region text
export function check_ffi(
	cbw: *msc.BotCbw,
	buf: *const u8,
	setup: *desc.SetupPacket,
	trb: *const xhci.Trb
): u32
	msc.cbw_inquiry(cbw, 1, 0)
	msc.cbw_test_unit_ready(cbw, 2, 0)
	msc.cbw_request_sense(cbw, 3, 0)
	msc.cbw_read_capacity10(cbw, 4, 0)
	msc.cbw_read10(cbw, 5, 0, 16, 4, 512)
	msc.cbw_write10(cbw, 6, 0, 32, 2, 512)
	local blk_cnt, blk_bytes = msc.decode_read_capacity10(buf)
	local csw_st: i32 = msc.csw_validate(buf, 5)
	hub.setup_get_hub_desc(setup, false, 9)
	hub.setup_get_port_status(setup, 1)
	hub.setup_set_port_feature(setup, 1, hub.PORT_FEAT_POWER)
	hub.setup_clear_port_feature(setup, 1, hub.PORT_FEAT_C_RESET)
	local route: u32 = hub.route_string_append(0, 0, 3)
	local tt: u8 = xhci.trb_type(trb)
	return (blk_cnt as u32) + blk_bytes + (csw_st as u32) + route + (tt as u32)
end
end
EOF
	"$HYDRO" check "$TMP/check_hydro.hydro"
	echo "PASS: ./hydro check succeeded importing & type-checking msc, hub & xhci!"
fi

echo "=== 5. Dual-Arch Runtime Vector & Negative Bounds Test Suite ==="
cat > "$TMP/runtime_test.asm" <<'EOF'
pin rt @ sysv_x64:r15, aapcs64:x28

import "std/elf64_exe.asm" as elf_exe
import "std/abi/linux.asm" as lsys
import "std/usb/desc.hydro" as usb_desc
import "std/usb/msc.hydro" as msc
import "std/usb/hub.hydro" as hub
import "std/usb/xhci.hydro" as xhci

org 0x400000

emit elf_exe.wx(entry=_start, text_end=text_end, mem_end=mem_end)

// ---- Test Vectors ----
align 8
// READ_CAPACITY(10): last_lba = 0x0000FFFF (65535 -> 65536 blocks), block_bytes = 512 (0x00000200)
v_rc10_512:
	byte 0x00, 0x00, 0xFF, 0xFF, 0x00, 0x00, 0x02, 0x00

// READ_CAPACITY(10): last_lba = 0xFFFFFFFF (u32 max -> 0x100000000 blocks), block_bytes = 4096 (0x00001000)
v_rc10_max:
	byte 0xFF, 0xFF, 0xFF, 0xFF, 0x00, 0x00, 0x10, 0x00

// READ_CAPACITY(10): zero block_bytes -> must return (0, 0)
v_rc10_zero_bsz:
	byte 0x00, 0x00, 0x00, 0xFF, 0x00, 0x00, 0x00, 0x00

// CSW valid OK (sig="USBS", tag=0x11223344, residue=0, status=0)
v_csw_ok:
	byte 0x55, 0x53, 0x42, 0x53, 0x44, 0x33, 0x22, 0x11, 0x00, 0x00, 0x00, 0x00, 0x00

// CSW valid FAILED (status=1)
v_csw_failed:
	byte 0x55, 0x53, 0x42, 0x53, 0x44, 0x33, 0x22, 0x11, 0x00, 0x00, 0x00, 0x00, 0x01

// CSW valid PHASE_ERROR (status=2)
v_csw_phase:
	byte 0x55, 0x53, 0x42, 0x53, 0x44, 0x33, 0x22, 0x11, 0x00, 0x00, 0x00, 0x00, 0x02

// CSW invalid status (status=3)
v_csw_bad_status:
	byte 0x55, 0x53, 0x42, 0x53, 0x44, 0x33, 0x22, 0x11, 0x00, 0x00, 0x00, 0x00, 0x03

// CSW bad signature ("USBC" instead of "USBS")
v_csw_bad_sig:
	byte 0x55, 0x53, 0x42, 0x43, 0x44, 0x33, 0x22, 0x11, 0x00, 0x00, 0x00, 0x00, 0x00

emit msc.text
emit hub.text
emit xhci.text

align 16
_fail:
	do
		let code @ abi.arg0
		sys_trap lsys.SYS_EXIT
	end

align 16
_start:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
		let r0 @ abi.ret0, r1 @ abi.ret1
		let t @ abi.s0, u @ abi.s1, v @ abi.s2
		frame save abi.lr, abi.s0, abi.s1, abi.s2, locals(cbw: u8[32], setup: u8[8]), align 16
			// ---- Test 1: MSC cbw_inquiry (with stale non-zero bytes & upper garbage on tag/lun) ----
			addr_stack @t, frame.cbw
			movi @u, 0xAAAAAAAAAAAAAAAA
			mem64[t + 0] = u
			mem64[t + 8] = u
			mem64[t + 16] = u
			mem64[t + 24] = u

			a0 := t
			movi @a1, 0xDEAD000012345678
			a2 = 0xF3
			invoke msc.cbw_inquiry

			u:32 = mem32[t + msc.BotCbw.signature]
			movi @v, msc.CBW_SIGNATURE
			if u:32 ~= v:32 then
				a0 = 1
				goto _fail
			end
			u:32 = mem32[t + msc.BotCbw.tag]
			movi @v, 0x12345678
			if u:32 ~= v:32 then
				a0 = 2
				goto _fail
			end
			u:32 = mem32[t + msc.BotCbw.data_len]
			if u ~= 36 then
				a0 = 3
				goto _fail
			end
			u = mem8[t + msc.BotCbw.flags]
			if u ~= 0x80 then
				a0 = 4
				goto _fail
			end
			u = mem8[t + msc.BotCbw.lun]
			if u ~= 3 then
				a0 = 5
				goto _fail
			end
			u = mem8[t + msc.BotCbw.cb_len]
			if u ~= 6 then
				a0 = 6
				goto _fail
			end
			u = mem8[t + msc.BotCbw.cb + 0]
			if u ~= 0x12 then
				a0 = 7
				goto _fail
			end
			u = mem8[t + msc.BotCbw.cb + 4]
			if u ~= 36 then
				a0 = 8
				goto _fail
			end
			u = mem8[t + msc.BotCbw.cb + 5]
			if u ~= 0 then
				a0 = 9
				goto _fail
			end
			u = mem8[t + msc.BotCbw.cb + 15]
			if u ~= 0 then
				a0 = 10
				goto _fail
			end

			// ---- Test 2: MSC cbw_test_unit_ready ----
			a0 := t
			a1 = 42
			a2 = 1
			invoke msc.cbw_test_unit_ready
			u:32 = mem32[t + msc.BotCbw.data_len]
			if u ~= 0 then
				a0 = 11
				goto _fail
			end
			u = mem8[t + msc.BotCbw.flags]
			if u ~= 0 then
				a0 = 12
				goto _fail
			end
			u = mem8[t + msc.BotCbw.cb_len]
			if u ~= 6 then
				a0 = 13
				goto _fail
			end
			u = mem8[t + msc.BotCbw.cb + 0]
			if u ~= 0 then
				a0 = 14
				goto _fail
			end

			// ---- Test 3: MSC cbw_request_sense ----
			a0 := t
			a1 = 43
			a2 = 2
			invoke msc.cbw_request_sense
			u:32 = mem32[t + msc.BotCbw.data_len]
			if u ~= 18 then
				a0 = 15
				goto _fail
			end
			u = mem8[t + msc.BotCbw.flags]
			if u ~= 0x80 then
				a0 = 16
				goto _fail
			end
			u = mem8[t + msc.BotCbw.cb + 0]
			if u ~= 0x03 then
				a0 = 17
				goto _fail
			end
			u = mem8[t + msc.BotCbw.cb + 4]
			if u ~= 18 then
				a0 = 18
				goto _fail
			end

			// ---- Test 4: MSC cbw_read_capacity10 ----
			a0 := t
			a1 = 44
			a2 = 0
			invoke msc.cbw_read_capacity10
			u:32 = mem32[t + msc.BotCbw.data_len]
			if u ~= 8 then
				a0 = 19
				goto _fail
			end
			u = mem8[t + msc.BotCbw.cb_len]
			if u ~= 10 then
				a0 = 20
				goto _fail
			end
			u = mem8[t + msc.BotCbw.cb + 0]
			if u ~= 0x25 then
				a0 = 21
				goto _fail
			end

			// ---- Test 5: MSC decode_read_capacity10 (normal, u32-max, zero block_bytes, null) ----
			addr.near @a0, v_rc10_512
			invoke msc.decode_read_capacity10
			movi @v, 65536
			if r0 ~= v then
				a0 = 22
				goto _fail
			end
			if r1 ~= 512 then
				a0 = 23
				goto _fail
			end

			addr.near @a0, v_rc10_max
			invoke msc.decode_read_capacity10
			movi @v, 0x100000000
			if r0 ~= v then
				a0 = 24
				goto _fail
			end
			movi @v, 4096
			if r1 ~= v then
				a0 = 25
				goto _fail
			end

			addr.near @a0, v_rc10_zero_bsz
			invoke msc.decode_read_capacity10
			if r0 ~= 0 then
				a0 = 26
				goto _fail
			end
			if r1 ~= 0 then
				a0 = 27
				goto _fail
			end

			a0 = 0
			invoke msc.decode_read_capacity10
			if r0 ~= 0 then
				a0 = 28
				goto _fail
			end
			if r1 ~= 0 then
				a0 = 29
				goto _fail
			end

			// ---- Test 6: MSC cbw_read10 (big-endian LBA + block_count, narrow param masking) ----
			a0 := t
			a1 = 100
			a2 = 0xA5
			movi @a3, 0x12345678
			movi @a4, 0xFFFF0004
			a5 = 512
			invoke msc.cbw_read10
			u:32 = mem32[t + msc.BotCbw.data_len]
			if u ~= 2048 then
				a0 = 30
				goto _fail
			end
			u = mem8[t + msc.BotCbw.flags]
			if u ~= 0x80 then
				a0 = 31
				goto _fail
			end
			u = mem8[t + msc.BotCbw.lun]
			if u ~= 5 then
				a0 = 32
				goto _fail
			end
			u = mem8[t + msc.BotCbw.cb_len]
			if u ~= 10 then
				a0 = 33
				goto _fail
			end
			u = mem8[t + msc.BotCbw.cb + 0]
			if u ~= 0x28 then
				a0 = 34
				goto _fail
			end
			u = mem8[t + msc.BotCbw.cb + 2]
			if u ~= 0x12 then
				a0 = 35
				goto _fail
			end
			u = mem8[t + msc.BotCbw.cb + 3]
			if u ~= 0x34 then
				a0 = 36
				goto _fail
			end
			u = mem8[t + msc.BotCbw.cb + 4]
			if u ~= 0x56 then
				a0 = 37
				goto _fail
			end
			u = mem8[t + msc.BotCbw.cb + 5]
			if u ~= 0x78 then
				a0 = 38
				goto _fail
			end
			u = mem8[t + msc.BotCbw.cb + 7]
			if u ~= 0x00 then
				a0 = 39
				goto _fail
			end
			u = mem8[t + msc.BotCbw.cb + 8]
			if u ~= 0x04 then
				a0 = 40
				goto _fail
			end

			// ---- Test 7: MSC cbw_write10 ----
			a0 := t
			a1 = 101
			a2 = 0
			movi @a3, 0xDEADBEEF
			movi @a4, 0x0102
			a5 = 512
			invoke msc.cbw_write10
			u:32 = mem32[t + msc.BotCbw.data_len]
			movi @v, 0x0102 * 512
			if u ~= v then
				a0 = 41
				goto _fail
			end
			u = mem8[t + msc.BotCbw.flags]
			if u ~= 0x00 then
				a0 = 42
				goto _fail
			end
			u = mem8[t + msc.BotCbw.cb + 0]
			if u ~= 0x2A then
				a0 = 43
				goto _fail
			end
			u = mem8[t + msc.BotCbw.cb + 2]
			if u ~= 0xDE then
				a0 = 44
				goto _fail
			end
			u = mem8[t + msc.BotCbw.cb + 5]
			if u ~= 0xEF then
				a0 = 45
				goto _fail
			end
			u = mem8[t + msc.BotCbw.cb + 7]
			if u ~= 0x01 then
				a0 = 46
				goto _fail
			end
			u = mem8[t + msc.BotCbw.cb + 8]
			if u ~= 0x02 then
				a0 = 47
				goto _fail
			end

			// Null dst guards for CBW builders (must not crash)
			a0 = 0
			a1 = 1
			a2 = 0
			invoke msc.cbw_inquiry
			a0 = 0
			a1 = 1
			a2 = 0
			invoke msc.cbw_test_unit_ready
			a0 = 0
			a1 = 1
			a2 = 0
			invoke msc.cbw_request_sense
			a0 = 0
			a1 = 1
			a2 = 0
			invoke msc.cbw_read_capacity10
			a0 = 0
			a1 = 1
			a2 = 0
			a3 = 0
			a4 = 1
			a5 = 512
			invoke msc.cbw_read10
			a0 = 0
			a1 = 1
			a2 = 0
			a3 = 0
			a4 = 1
			a5 = 512
			invoke msc.cbw_write10

			// ---- Test 8: MSC csw_validate ----
			addr.near @a0, v_csw_ok
			movi @a1, 0xCAFE000011223344
			invoke msc.csw_validate
			if r0 ~= msc.CSW_OK then
				a0 = 48
				goto _fail
			end

			addr.near @a0, v_csw_failed
			movi @a1, 0x11223344
			invoke msc.csw_validate
			if r0 ~= msc.CSW_FAILED then
				a0 = 49
				goto _fail
			end

			addr.near @a0, v_csw_phase
			movi @a1, 0x11223344
			invoke msc.csw_validate
			if r0 ~= msc.CSW_PHASE_ERROR then
				a0 = 50
				goto _fail
			end

			// Bad status (3) -> -1
			addr.near @a0, v_csw_bad_status
			movi @a1, 0x11223344
			invoke msc.csw_validate
			v = -1
			if r0 ~= v then
				a0 = 51
				goto _fail
			end

			// Bad signature -> -1
			addr.near @a0, v_csw_bad_sig
			movi @a1, 0x11223344
			invoke msc.csw_validate
			v = -1
			if r0 ~= v then
				a0 = 52
				goto _fail
			end

			// Bad tag -> -1
			addr.near @a0, v_csw_ok
			movi @a1, 0x11223345
			invoke msc.csw_validate
			v = -1
			if r0 ~= v then
				a0 = 53
				goto _fail
			end

			// Null buf -> -1
			a0 = 0
			movi @a1, 0x11223344
			invoke msc.csw_validate
			v = -1
			if r0 ~= v then
				a0 = 54
				goto _fail
			end

			// ---- Test 9: Hub Setup Packet Builders ----
			addr_stack @t, frame.setup
			// USB 2.0 hub desc (is_ss=0, with upper garbage 0x100 to verify narrow bool masking)
			a0 := t
			a1 = 0x100
			a2 = 9
			invoke hub.setup_get_hub_desc
			u = mem64[t]
			movi @v, 0x00090000290006A0
			if u ~= v then
				a0 = 55
				goto _fail
			end

			// USB 3.x SuperSpeed hub desc (is_ss=1)
			a0 := t
			a1 = 1
			a2 = 12
			invoke hub.setup_get_hub_desc
			u = mem64[t]
			movi @v, 0x000C00002A0006A0
			if u ~= v then
				a0 = 56
				goto _fail
			end

			// GET_STATUS(port=3)
			a0 := t
			a1 = 3
			invoke hub.setup_get_port_status
			u = mem64[t]
			movi @v, 0x00040003000000A3
			if u ~= v then
				a0 = 57
				goto _fail
			end

			// SET_FEATURE(port=2, PORT_FEAT_POWER=8)
			a0 := t
			a1 = 2
			a2 = hub.PORT_FEAT_POWER
			invoke hub.setup_set_port_feature
			u = mem64[t]
			movi @v, 0x0000000200080323
			if u ~= v then
				a0 = 58
				goto _fail
			end

			// CLEAR_FEATURE(port=2, PORT_FEAT_C_RESET=20)
			a0 := t
			a1 = 2
			a2 = hub.PORT_FEAT_C_RESET
			invoke hub.setup_clear_port_feature
			u = mem64[t]
			movi @v, 0x0000000200140123
			if u ~= v then
				a0 = 59
				goto _fail
			end

			// Null dst guards for Hub setup builders
			a0 = 0
			a1 = 0
			a2 = 9
			invoke hub.setup_get_hub_desc
			a0 = 0
			a1 = 1
			invoke hub.setup_get_port_status
			a0 = 0
			a1 = 1
			a2 = hub.PORT_FEAT_RESET
			invoke hub.setup_set_port_feature
			a0 = 0
			a1 = 1
			a2 = hub.PORT_FEAT_C_CONNECTION
			invoke hub.setup_clear_port_feature

			// ---- Test 10: Hub Multi-Tier xHCI route_string_append ----
			a0 = 0
			a1 = 0
			a2 = 3
			invoke hub.route_string_append
			if r0 ~= 0x00003 then
				a0 = 60
				goto _fail
			end

			a0 := r0
			a1 = 1
			a2 = 7
			invoke hub.route_string_append
			if r0 ~= 0x00073 then
				a0 = 61
				goto _fail
			end

			a0 := r0
			a1 = 2
			a2 = 12
			invoke hub.route_string_append
			if r0 ~= 0x00C73 then
				a0 = 62
				goto _fail
			end

			a0 := r0
			a1 = 3
			a2 = 2
			invoke hub.route_string_append
			movi @v, 0x02C73
			if r0 ~= v then
				a0 = 63
				goto _fail
			end

			// Depth 4 with port=20 -> clamped to 15 (0xF)
			a0 := r0
			a1 = 4
			a2 = 20
			invoke hub.route_string_append
			movi @v, 0xF2C73
			if r0 ~= v then
				a0 = 64
				goto _fail
			end

			// Depth 5 (out of range) -> unchanged, upper bits above 20 masked off
			movi @a0, 0xFFF12345
			a1 = 5
			a2 = 9
			invoke hub.route_string_append
			movi @v, 0x12345
			if r0 ~= v then
				a0 = 65
				goto _fail
			end

			// ---- Test 11: xHCI xECP, PORTSC & HCCPARAMS1 Constants ----
			// Simulate Supported Protocol DW0 (major=3, minor=0, next=4, id=2) = 0x03000402
			movi @u, 0x03000402
			v := u
			v >>= xhci.XECP_PROTO_MAJOR_SHIFT
			v &= 0xFF
			if v ~= 3 then
				a0 = 66
				goto _fail
			end
			v := u
			v >>= xhci.XECP_PROTO_MINOR_SHIFT
			v &= 0xFF
			if v ~= 0 then
				a0 = 67
				goto _fail
			end
			// Simulate Supported Protocol DW2 (port_off=5, port_cnt=4) = 0x00000405
			movi @u, 0x00000405
			v := u
			v &= xhci.XECP_PROTO_PORT_OFF_MASK
			if v ~= 5 then
				a0 = 68
				goto _fail
			end
			v := u
			v >>= xhci.XECP_PROTO_PORT_CNT_SHIFT
			v &= 0xFF
			if v ~= 4 then
				a0 = 69
				goto _fail
			end
			// Simulate DW3 slot_type=1
			movi @u, 0x00000021
			v := u
			v &= xhci.XECP_PROTO_SLOT_TYPE_MASK
			if v ~= 1 then
				a0 = 70
				goto _fail
			end
			// Verify bitmasks
			movi @u, xhci.USBLEGSUP_BIOS_OWNED | xhci.USBLEGSUP_OS_OWNED
			movi @v, 0x01010000
			if u ~= v then
				a0 = 71
				goto _fail
			end
			u = xhci.USBLEGCTLSTS_OFF
			if u ~= 4 then
				a0 = 72
				goto _fail
			end
			movi @u, xhci.USBLEGCTLSTS_SMI_CLEAR
			movi @v, 0xE0000000
			if u ~= v then
				a0 = 73
				goto _fail
			end
			movi @u, xhci.PORTSC_RW1C_MASK
			movi @v, 0x00FE0000
			if u ~= v then
				a0 = 74
				goto _fail
			end
			movi @u, xhci.PORTSC_WPR | xhci.PORTSC_WRC
			movi @v, 0x80080000
			if u ~= v then
				a0 = 75
				goto _fail
			end
			u = xhci.ERDP_EHB | xhci.HCCPARAMS1_CSZ | xhci.HCCPARAMS1_AC64
			if u ~= 0x0D then
				a0 = 76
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
echo "PASS: sysv_x64 runtime test suite passed (all 76 assertions)."

"$SAPPHIRE" build --target aapcs64 "$TMP/runtime_test.asm" -o "$TMP/test_a64"
chmod +x "$TMP/test_a64"
run_a64 "$TMP/test_a64"
echo "PASS: aapcs64 (qemu-aarch64) runtime test suite passed (all 76 assertions)."

echo "ALL USB EXT (MSC, HUB & xHCI xECP) TESTS PASSED!"
