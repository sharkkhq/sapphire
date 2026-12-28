#!/usr/bin/env bash
set -euo pipefail
source "$(dirname "$0")/test_common.sh"

SAPPHIRE="${SAPPHIRE:-./sapphire}"
HYDRO="${HYDRO:-./hydro}"
TMP="$(mktemp -d /tmp/opencode/test_std_rfb_rsp.XXXXXX)"
trap 'rm -rf "$TMP"' EXIT

echo "=== 1. 6-ABI contract/lint/fmt/pin-safe & 0-byte import check (std/net/rfb & std/net/gdb_rsp) ==="
for m in std/net/rfb.hydro std/net/gdb_rsp.hydro; do
	"$SAPPHIRE" check --target sysv_x64,aapcs64,win64_x64,win64_a64,darwin_x64,darwin_a64 \
		--check-unemitted --std-pin --pin-safe --lint --fmt "$m" >/dev/null
done

cat > "$TMP/zero.asm" <<'EOF'
import "std/net/rfb.hydro" as rfb
import "std/net/gdb_rsp.hydro" as gdbrsp
EOF
for tgt in sysv_x64 aapcs64 win64_x64 win64_a64 darwin_x64 darwin_a64; do
	"$SAPPHIRE" build --target "$tgt" "$TMP/zero.asm" -o "$TMP/zero_$tgt.bin"
	sz="$(wc -c < "$TMP/zero_$tgt.bin")"
	if [ "$sz" -ne 0 ]; then
		echo "FAIL: non-zero import size ($sz bytes) on $tgt"
		exit 1
	fi
done

echo "=== 2. Dual-arch runtime test: RFB 3.8 handshake/fb/input + GDB RSP framing/regs/mem/bp ==="
cat > "$TMP/test_logic.hydro" <<'EOF'
module_version 1, 0, 0

import "std/mem.hydro" as smem
import "std/net/rfb.hydro" as rfb
import "std/net/gdb_rsp.hydro" as gdbrsp

region text
	export function run_tests(): u64
		// ---- Part A: RFB 3.8 Server ----
		local srv: rfb.Server
		rfb.init(&srv, 2, 2)
		local tx: [256]u8
		local gn: usize = rfb.emit_greeting(&srv, &tx[0], 256)
		if gn ~= rfb.GREETING_LEN or tx[0] ~= 0x52 or tx[11] ~= 0x0A then
			return 1
		end

		local fb: [16]u8
		fb[0] = 0x11; fb[1] = 0x22; fb[2] = 0x33; fb[3] = 0xFF
		fb[4] = 0x44; fb[5] = 0x55; fb[6] = 0x66; fb[7] = 0xFF
		local surf: rfb.SurfaceView
		surf.pixels = &fb[0] as *const u8
		surf.width = 2
		surf.height = 2
		surf.stride = 8
		surf._pad = 0
		surf.cap_bytes = 16

		// Client version "RFB 003.008\n"
		local rx: [32]u8
		local _c0 = smem.copy(&rx[0], &tx[0], 12)
		local fd: rfb.FeedDesc
		fd.rx = &rx[0] as *const u8
		fd.rx_len = 12
		fd.tx = &tx[0]
		fd.tx_cap = 256
		fd.surf = &surf
		local cons1, sent1 = rfb.feed_client(&srv, &fd)
		if cons1 ~= 12 or sent1 ~= 2 or srv.state ~= rfb.STATE_SEC_CHOICE then
			return 2
		end

		// Client security choice = 1 (None)
		rx[0] = 1
		fd.rx_len = 1
		local cons2, sent2 = rfb.feed_client(&srv, &fd)
		if cons2 ~= 1 or sent2 ~= 4 or srv.state ~= rfb.STATE_CLIENT_INIT then
			return 3
		end

		// ClientInit shared = 1 -> ServerInit (32 bytes, "Sapphire")
		rx[0] = 1
		fd.rx_len = 1
		local cons3, sent3 = rfb.feed_client(&srv, &fd)
		if cons3 ~= 1 or sent3 ~= rfb.SERVER_INIT_LEN or srv.state ~= rfb.STATE_READY then
			return 4
		end
		if tx[24] ~= 0x53 or tx[31] ~= 0x65 then
			return 5
		end

		// FramebufferUpdateRequest (msg=3, inc=0, x=0, y=0, w=2, h=1) -> 16 + 8 = 24 bytes
		local _z1 = smem.zero(&rx[0], 10)
		rx[0] = 3; rx[7] = 2; rx[9] = 1
		fd.rx_len = 10
		local cons4, sent4 = rfb.feed_client(&srv, &fd)
		if cons4 ~= 10 or sent4 ~= 24 or tx[16] ~= 0x11 or tx[20] ~= 0x44 then
			return 6
		end

		// KeyEvent (msg=4, down=1, key='A'=0x41)
		local _z2 = smem.zero(&rx[0], 8)
		rx[0] = 4; rx[1] = 1; rx[7] = 0x41
		fd.rx_len = 8
		local cons5, _s5 = rfb.feed_client(&srv, &fd)
		if cons5 ~= 8 or srv.key_events ~= 1 or srv.last_event.key_or_btn ~= 0x41 then
			return 7
		end

		// ---- Part B: GDB RSP Stub ----
		local stub: gdbrsp.Stub
		gdbrsp.init(&stub)
		local tgt: gdbrsp.Target
		local _zt = smem.zero(&tgt as *u8, sizeof(gdbrsp.Target))
		local ram: [16]u8
		ram[0] = 0xDE; ram[1] = 0xAD; ram[2] = 0xBE; ram[3] = 0xEF
		tgt.pc = 0x1000
		tgt.regs[0] = 0x12345678
		tgt.ram = &ram[0]
		tgt.ram_size = 16
		tgt.stop_sig = 5

		local pkt: [64]u8
		local out: [512]u8
		local pd: gdbrsp.PacketDesc
		pd.rx = &pkt[0] as *const u8
		pd.tx = &out[0]
		pd.tx_cap = 512

		// Frame & handle "?"
		local qmark: [1]u8
		qmark[0] = 63 // '?'
		local flen: usize = gdbrsp.frame_packet(&qmark[0] as *const u8, 1, &pkt[0], 64)
		if flen ~= 5 then
			return 10
		end
		pd.rx_len = flen
		local r1: usize = gdbrsp.handle_packet(&stub, &tgt, &pd)
		if r1 ~= 8 or out[0] ~= 43 or out[2] ~= 83 or out[3] ~= 48 or out[4] ~= 53 then
			return 11
		end

		// Breakpoint insert Z0,1000,1 & check has_breakpoint
		local z0: [9]u8
		z0[0] = 90; z0[1] = 48; z0[2] = 44; z0[3] = 49; z0[4] = 48; z0[5] = 48; z0[6] = 48; z0[7] = 44; z0[8] = 49
		pd.rx_len = gdbrsp.frame_packet(&z0[0] as *const u8, 9, &pkt[0], 64)
		local r2: usize = gdbrsp.handle_packet(&stub, &tgt, &pd)
		if r2 == 0 or not gdbrsp.has_breakpoint(&stub, 0x1000) then
			return 12
		end

		// Memory read m0,4 -> deadbeef
		local mr: [4]u8
		mr[0] = 109; mr[1] = 48; mr[2] = 44; mr[3] = 52
		pd.rx_len = gdbrsp.frame_packet(&mr[0] as *const u8, 4, &pkt[0], 64)
		local r3: usize = gdbrsp.handle_packet(&stub, &tgt, &pd)
		if r3 < 13 or out[2] ~= 100 or out[3] ~= 101 or out[4] ~= 97 or out[5] ~= 100 then
			return 13
		end

		// Bad checksum -> '-' and packets_bad == 1
		pkt[pd.rx_len - 1] = 48
		pkt[pd.rx_len - 2] = 48
		local r4: usize = gdbrsp.handle_packet(&stub, &tgt, &pd)
		if r4 ~= 1 or out[0] ~= 45 or stub.packets_bad ~= 1 then
			return 14
		end

		// Reverse step "bs"
		local bs: [2]u8
		bs[0] = 98; bs[1] = 115
		pd.rx_len = gdbrsp.frame_packet(&bs[0] as *const u8, 2, &pkt[0], 64)
		local _r5 = gdbrsp.handle_packet(&stub, &tgt, &pd)
		if stub.last_action ~= gdbrsp.ACTION_REV_STEP then
			return 15
		end
		return 0
	end
end
EOF

"$HYDRO" compile --reproducible "$TMP/test_logic.hydro" -o "$TMP/test_logic.asm"
cat > "$TMP/test_exe.asm" <<EOF
import "std/host_exe.asm" as host
import "std/mem.hydro" as smem
import "std/net/rfb.hydro" as rfb
import "std/net/gdb_rsp.hydro" as gdbrsp
import "$TMP/test_logic.asm" as logic

org host.ORG_BASE
emit host.header_wx(entry=host._start, text_end=text_end, mem_end=mem_end)
emit host.start_main(entry_fn=main)

main:
	do
		tail_invoke logic.run_tests
	end

emit smem.text
emit rfb.text
emit gdbrsp.rodata
emit gdbrsp.text
emit logic.text

align host.PAGE_SIZE
text_end:
emit host.footer
mem_end:
EOF

"$SAPPHIRE" build --target sysv_x64 "$TMP/test_exe.asm" -o "$TMP/test_x64"
chmod +x "$TMP/test_x64"
run_x64 "$TMP/test_x64"

"$SAPPHIRE" build --target aapcs64 "$TMP/test_exe.asm" -o "$TMP/test_a64"
chmod +x "$TMP/test_a64"
if [ "$HOST_ARCH" = "aarch64" ] || [ -n "${A64_QEMU:-}" ]; then
	run_a64 "$TMP/test_a64"
fi

echo "PASS: std/net/rfb & std/net/gdb_rsp verified across 6 ABIs + runtime tests!"
