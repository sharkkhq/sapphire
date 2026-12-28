#!/usr/bin/env bash
# tests/test_std_hw_nic.sh — Dual-Arch (sysv_x64 + aapcs64 + darwin_a64) IEEE 802.3 MII PHY
# & Freestanding Intel/Realtek NIC Core Suite (Issue #118)
set -euo pipefail
source "$(dirname "$0")/test_common.sh"

SAPPHIRE="${SAPPHIRE:-./sapphire}"
TMP=$(mktemp -d /tmp/opencode/test_std_hw_nic.XXXXXX 2>/dev/null || mktemp -d /tmp/test_std_hw_nic.XXXXXX)
trap 'rm -rf "$TMP"' EXIT

MODULES=(
	std/hw/mii.hydro
	std/hw/nic/r8169.hydro
	std/hw/nic/e1000e.hydro
	std/hw/nic/igb.hydro
)

echo "=== 1. Zero-Byte-on-Import & Layer 0/1 Freestanding Check ==="
cat > "$TMP/import_only.asm" <<'EOF'
import "std/hw/mii.hydro" as mii
import "std/hw/nic/r8169.hydro" as r8169
import "std/hw/nic/e1000e.hydro" as e1000e
import "std/hw/nic/igb.hydro" as igb
EOF

for abi in sysv_x64 aapcs64 darwin_a64; do
	"$SAPPHIRE" build --target "$abi" "$TMP/import_only.asm" -o "$TMP/imp_${abi}.bin"
	sz=$(wc -c < "$TMP/imp_${abi}.bin")
	if [ "$sz" -ne 0 ]; then
		echo "FAIL: import-only emitted $sz bytes on $abi (expected 0)"
		exit 1
	fi
done

if grep -rnE 'import[[:space:]]+"std/(os|abi/(linux|darwin|win32))' "${MODULES[@]}"; then
	echo "FAIL: Layer 1 NIC/MII module imports OS module"
	exit 1
fi
if grep -rnE '(^|[[:space:]])(svc|syscall|sys_trap)([[:space:]]|$)' "${MODULES[@]}"; then
	echo "FAIL: Layer 1 NIC/MII module contains svc/syscall/sys_trap"
	exit 1
fi
if grep -rn 'abi\.s5' "${MODULES[@]}"; then
	echo "FAIL: abi.s5 found in Layer 1 NIC/MII module"
	exit 1
fi
echo "PASS: 0-byte import on sysv_x64/aapcs64/darwin_a64 and 100% Layer 1 freestanding + pin-safe."

echo "=== 2. Per-File --no-simd --contracts --lint --fmt --pin-safe Gate ==="
for mod in "${MODULES[@]}"; do
	mod_out=$("$SAPPHIRE" check --target sysv_x64,aapcs64,darwin_a64 --no-simd --contracts --lint --fmt --pin-safe "$mod")
	if [ "$(printf '%s\n' "$mod_out" | grep -c '0 violated, 0 unproven, 0 findings')" -ne 3 ]; then
		echo "$mod_out"
		echo "FAIL: $mod failed per-file --contracts --lint --fmt --pin-safe gate"
		exit 1
	fi
done
echo "PASS: All 4 modules passed per-file --no-simd --contracts --lint --fmt --pin-safe (0 findings on all 3 targets)!"

echo "=== 3. Combined Pin-Safe Contract Proof (sysv_x64, aapcs64, darwin_a64) ==="
cat > "$TMP/check_all.asm" <<'EOF'
pin rt @ sysv_x64:r15, aapcs64:x28, darwin_a64:x28

import "std/mem.hydro" as mem
import "std/hash/crc32.hydro" as crc32
import "std/hw/mii.hydro" as mii
import "std/hw/nic/r8169.hydro" as r8169
import "std/hw/nic/e1000e.hydro" as e1000e
import "std/hw/nic/igb.hydro" as igb

org 0x400000

emit crc32.rodata
emit crc32.text
emit mem.text
emit mii.text
emit r8169.text
emit e1000e.text
emit igb.text
EOF

check_out=$("$SAPPHIRE" check --target sysv_x64,aapcs64,darwin_a64 --no-simd --contracts --lint --fmt "$TMP/check_all.asm")
echo "$check_out"
if [ "$(printf '%s\n' "$check_out" | grep -c '0 violated, 0 unproven, 0 findings')" -ne 3 ]; then
	echo "FAIL: combined contract proof failed"
	exit 1
fi
if [ "$(printf '%s\n' "$check_out" | grep -c '0 proven')" -ne 0 ]; then
	echo "FAIL: expected non-zero proven contracts in combined proof"
	exit 1
fi
echo "PASS: Combined pin-safe contract proof passed with 0 violated, 0 unproven, 0 findings on all 3 targets!"

if [ -x ./hydro ]; then
	echo "=== 4. Hydro FFI Check (all 4 modules) ==="
	cat > "$TMP/check_hydro.hydro" <<'EOF'
import "std/hw/mii.hydro" as mii
import "std/hw/nic/r8169.hydro" as r8169
import "std/hw/nic/e1000e.hydro" as e1000e
import "std/hw/nic/igb.hydro" as igb

region text
export function check_mii_r8169(st: *r8169.RtlState, mac: *const u8, buf: *u8, pval: *u16): u64
	local s1: u32 = mii.decode_link_mbps(0x796d, 0x01e1, 0x01e1, 0x0200, 0x0800)
	local s2: u32 = mii.decode_mmd_mbps(0x1180, 0x0860)
	local fd: bool = mii.decode_full_duplex(0x01e1, 0x01e1, 0x0200, 0x0800)

	local rf: u32 = r8169.classify_pci_id(0x8125)
	local rg: u32 = r8169.classify_txconfig_xid(0x64100000)
	local mb: u32 = r8169.multicast_hash_bit(mac)
	r8169.set_multicast(st, mac, 1)
	local pr: i32 = r8169.phy_read(st, 0, pval)
	local pw: i32 = r8169.phy_write(st, 0, 0x1200)
	local or1: i32 = r8169.phy_ocp_read(st, 0xa5d4, pval)
	local ow1: i32 = r8169.phy_ocp_write(st, 0xa5d4, 0x0080)
	r8169.mask_irqs(st)
	local irq: u32 = r8169.handle_irq(st)
	local spd: u32 = r8169.read_link_speed(st)
	local ini: i32 = r8169.init(st)
	local txr: i32 = r8169.tx_submit(st, mac, 60, 0)
	local rxr: i32 = r8169.rx_poll(st, buf, 1518)
	r8169.quiesce(st)

	if fd and pr == 0 and pw == 0 and or1 == 0 and ow1 == 0 and ini == 0 and txr == 0 and rxr >= 0 then
		return (s1 as u64) + (s2 as u64) + (rf as u64) + (rg as u64) + (mb as u64) + (irq as u64) + (spd as u64)
	end
	return 0
end

export function check_intel(etx: *e1000e.LegacyTxDesc, itx: *igb.AdvTxDesc, irx: *const igb.AdvRxWbDesc): u64
	local ef: u32 = e1000e.classify_pci_id(0x10d3)
	local e8: bool = e1000e.is_82574_family(0x10d3)
	local mr: u32 = e1000e.mdic_read_cmd(1, 0)
	local mw: u32 = e1000e.mdic_write_cmd(1, 0, 0x1200)
	e1000e.tx_desc_fill(etx, 0x100000, 64, 0x0b)

	local gf: u32 = igb.classify_pci_id(0x15f2)
	igb.adv_tx_desc_fill(itx, 0x200000, 64, igb.TXD_ADV_CMD_FLAGS)
	local gd: bool = igb.adv_rx_wb_done(irx)
	local gl: u16 = igb.adv_rx_wb_len(irx)
	local gs: u32 = igb.status_speed_mbps(0x0402, true)

	if e8 and gd then
		return (ef as u64) + (mr as u64) + (mw as u64) + (gf as u64) + (gl as u64) + (gs as u64)
	end
	return 0
end
end
EOF
	./hydro check "$TMP/check_hydro.hydro"
	echo "PASS: ./hydro check succeeded across all 4 modules!"
fi

echo "=== 5. Dual-Arch Runtime Verification (MII + e1000e + igb/igc + r8169 MMIO/DMA Simulator) ==="
cat > "$TMP/test_nic_rt.asm" <<'EOF'
org 0x400000

import "std/elf64_exe.asm" as elf_exe
import "std/abi/linux.asm" as sys
import "std/mem.hydro" as mem
import "std/hash/crc32.hydro" as crc32
import "std/hw/mii.hydro" as mii
import "std/hw/nic/r8169.hydro" as rtl
import "std/hw/nic/e1000e.hydro" as e1000e
import "std/hw/nic/igb.hydro" as igb

struct SimNic, layout=c
	xid:                u32
	is_8125_class:      u32
	mac_lo:             u32
	mac_hi:             u32
	mar0:               u32
	mar4:               u32
	tnpds_lo:           u32
	tnpds_hi:           u32
	rdsar_lo:           u32
	rdsar_hi:           u32
	chip_cmd:           u32
	reset_ticks:        u32
	reset_count:        u32
	tx_config:          u32
	last_tx_cfg_wr:     u32
	rx_config:          u32
	cfg9346:            u32
	cfg9346_unlocked:   u32
	cfg9346_unlock_cnt: u32
	cfg9346_lock_cnt:   u32
	cfg9346_violations: u32
	cplus_cmd:          u32
	rx_max_size:        u32
	max_tx_pkt_size:    u32
	intr_mitigate:      u32
	phy_status:         u32
	imr_val:            u32
	isr_val:            u32
	imr16_writes:       u32
	imr32_writes:       u32
	tppoll_8168_cnt:    u32
	tppoll_8125_cnt:    u32
	phyar_reg:          u32
	phyar_reads:        u32
	phyar_writes:       u32
	gphy_ocp_reg:       u32
	ocp_reads:          u32
	ocp_writes:         u32
	ocp_a5d4:           u32
	hw_tx_idx:          u32
	hw_rx_idx:          u32
	hw_tx_done:         u32
	eor_mismatch:       u32
	last_tx_len:        u32
	last_tx_opts2:      u32
	dma_sync_cnt:       u32
	sleep_cnt:          u32
	clock_ticks:        u64
	arena_ptr:          u64
	phy_regs:           u16[32]
end
assert SimNic.SIZE == 0x110

struct SimArena, layout=c
	rx_ring:      u8[rtl.RING_BYTES]
	tx_ring:      u8[rtl.RING_BYTES]
	rx_bufs:      u8[rtl.BUF_POOL_BYTES]
	tx_bufs:      u8[rtl.BUF_POOL_BYTES]
	rx_iova:      u64[rtl.NRX]
	tx_iova:      u64[rtl.NTX]
	ops:          u8[rtl.RtlOps.SIZE]
	rtl_state:    u8[rtl.RtlState.SIZE]
	pad_0:        u8[8]
	sim:          u8[SimNic.SIZE]
	tx_frame_buf: u8[2048]
	rx_frame_buf: u8[2048]
	cap_tx_buf:   u8[2048]
	e_tx_desc:    u8[e1000e.LegacyTxDesc.SIZE]
	i_tx_desc:    u8[igb.AdvTxDesc.SIZE]
	i_rx_wb:      u8[igb.AdvRxWbDesc.SIZE]
end
assert (SimArena.rx_ring & 0xff) == 0
assert (SimArena.tx_ring & 0xff) == 0

emit elf_exe.wx(entry=_start, text_end=file_end, mem_end=file_end + SimArena.SIZE)

_start:
	do
		let a0 @ abi.arg0, r0 @ abi.ret0
		invoke run_all_tests
		a0 := r0
		sys_trap sys.SYS_EXIT_GROUP
	end

fail:
	do
		let code @ abi.arg0
		sys_trap sys.SYS_EXIT_GROUP
	end

sim_process_tx_dma:
	do
		let sim_s @ abi.s0, arena_s @ abi.s1, idx_s @ abi.s2, desc_s @ abi.s3, opts1_s @ abi.s4
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, t0 @ abi.t0, t1 @ abi.t1

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(flen: u64), align 16
			sim_s := a0
			arena_s = mem64[sim_s + SimNic.arena_ptr]

			a2 = rtl.NTX
			while a2 ~= 0 do
				idx_s:32 = mem32[sim_s + SimNic.hw_tx_idx]
				idx_s &= rtl.RING_MASK
				desc_s := arena_s
				movi @t0, SimArena.tx_ring
				desc_s += t0
				t0 := idx_s
				t0 <<= 4
				desc_s += t0

				opts1_s:32 = mem32[desc_s + rtl.RtlDesc.opts1]
				movi @t0, rtl.DESC_OWN
				t0 &= opts1_s
				if t0 == 0 then
					break
				end

				movi @t0, rtl.DESC_EOR
				t0 &= opts1_s
				if idx_s == rtl.RING_MASK then
					if t0 == 0 then
						t1 = 1
						mem32[sim_s + SimNic.eor_mismatch] = t1:32
					end
				else
					if t0 ~= 0 then
						t1 = 1
						mem32[sim_s + SimNic.eor_mismatch] = t1:32
					end
				end

				t0 := arena_s
				movi @t1, SimArena.tx_iova
				t0 += t1
				t0 = mem64[t0 + idx_s * 8]
				t1 = mem64[desc_s + rtl.RtlDesc.addr]
				if t0 ~= t1 then
					t1 = 2
					mem32[sim_s + SimNic.eor_mismatch] = t1:32
				end

				t0 := opts1_s
				t0 &= rtl.DESC_RX_LEN_MASK
				mem64[stack + frame.flen] = t0
				mem32[sim_s + SimNic.last_tx_len] = t0:32
				t0:32 = mem32[desc_s + rtl.RtlDesc.opts2]
				mem32[sim_s + SimNic.last_tx_opts2] = t0:32

				t0 = mem64[stack + frame.flen]
				if t0 <=u 2048 then
					a0 := arena_s
					movi @t1, SimArena.cap_tx_buf
					a0 += t1
					a1 := arena_s
					movi @t1, SimArena.tx_bufs
					a1 += t1
					t1 := idx_s
					t1 <<= 11
					a1 += t1
					a2 := t0
					invoke mem.copy
				end

				movi @t0, 0x7fffffff
				opts1_s &= t0
				mem32[desc_s + rtl.RtlDesc.opts1] = opts1_s:32

				t0:32 = mem32[sim_s + SimNic.isr_val]
				t0 |= rtl.IRQ_TX_OK
				mem32[sim_s + SimNic.isr_val] = t0:32

				t0:32 = mem32[sim_s + SimNic.hw_tx_done]
				t0 += 1
				mem32[sim_s + SimNic.hw_tx_done] = t0:32

				idx_s += 1
				idx_s &= rtl.RING_MASK
				mem32[sim_s + SimNic.hw_tx_idx] = idx_s:32

				a2 = rtl.NTX
				t0:32 = mem32[sim_s + SimNic.hw_tx_done]
				if t0 >=u 256 then
					break
				end
			end
		end
		ret
	end

sim_read8:
	do
		let sim @ abi.arg0, off @ abi.arg1, r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		if off == rtl.REG_CHIP_CMD then
			t0:32 = mem32[sim + SimNic.reset_ticks]
			if t0 ~= 0 then
				t0 -= 1
				mem32[sim + SimNic.reset_ticks] = t0:32
				if t0 == 0 then
					t1:32 = mem32[sim + SimNic.chip_cmd]
					movi @t0, 0xef
					t1 &= t0
					mem32[sim + SimNic.chip_cmd] = t1:32
				end
			end
			r0:32 = mem32[sim + SimNic.chip_cmd]
			r0 &= 0xff
			ret
		elseif off == rtl.REG_CFG9346 then
			r0:32 = mem32[sim + SimNic.cfg9346]
			r0 &= 0xff
			ret
		elseif off == rtl.REG_PHY_STATUS then
			r0:32 = mem32[sim + SimNic.phy_status]
			r0 &= 0xff
			ret
		elseif off == rtl.REG_MAX_TX_PKT_SIZE then
			r0:32 = mem32[sim + SimNic.max_tx_pkt_size]
			r0 &= 0xff
			ret
		end
		r0 = 0
		ret
	end

sim_read16:
	do
		let sim @ abi.arg0, off @ abi.arg1, r0 @ abi.ret0
		if off == rtl.REG_MAC4 then
			r0:32 = mem32[sim + SimNic.mac_hi]
			r0 &= 0xffff
			ret
		elseif off == rtl.REG_IMR_8168 then
			r0:32 = mem32[sim + SimNic.imr_val]
			r0 &= 0xffff
			ret
		elseif off == rtl.REG_ISR_8168 then
			r0:32 = mem32[sim + SimNic.isr_val]
			r0 &= 0xffff
			ret
		elseif off == rtl.REG_CPLUS_CMD then
			r0:32 = mem32[sim + SimNic.cplus_cmd]
			r0 &= 0xffff
			ret
		elseif off == rtl.REG_RX_MAX_SIZE then
			r0:32 = mem32[sim + SimNic.rx_max_size]
			r0 &= 0xffff
			ret
		elseif off == rtl.REG_INTR_MITIGATE then
			r0:32 = mem32[sim + SimNic.intr_mitigate]
			r0 &= 0xffff
			ret
		end
		r0 = 0
		ret
	end

sim_read32:
	do
		let sim @ abi.arg0, off @ abi.arg1, r0 @ abi.ret0
		if off == rtl.REG_MAC0 then
			r0:32 = mem32[sim + SimNic.mac_lo]
			ret
		elseif off == rtl.REG_MAR0 then
			r0:32 = mem32[sim + SimNic.mar0]
			ret
		elseif off == rtl.REG_MAR4 then
			r0:32 = mem32[sim + SimNic.mar4]
			ret
		elseif off == rtl.REG_TNPDS_LO then
			r0:32 = mem32[sim + SimNic.tnpds_lo]
			ret
		elseif off == rtl.REG_TNPDS_HI then
			r0:32 = mem32[sim + SimNic.tnpds_hi]
			ret
		elseif off == rtl.REG_IMR0_8125 then
			r0:32 = mem32[sim + SimNic.imr_val]
			ret
		elseif off == rtl.REG_ISR0_8125 then
			r0:32 = mem32[sim + SimNic.isr_val]
			ret
		elseif off == rtl.REG_TX_CONFIG then
			r0:32 = mem32[sim + SimNic.tx_config]
			ret
		elseif off == rtl.REG_RX_CONFIG then
			r0:32 = mem32[sim + SimNic.rx_config]
			ret
		elseif off == rtl.REG_PHYAR then
			r0:32 = mem32[sim + SimNic.phyar_reg]
			ret
		elseif off == rtl.REG_PHY_STATUS then
			r0:32 = mem32[sim + SimNic.phy_status]
			ret
		elseif off == rtl.REG_GPHY_OCP then
			r0:32 = mem32[sim + SimNic.gphy_ocp_reg]
			ret
		elseif off == rtl.REG_RDSAR_LO then
			r0:32 = mem32[sim + SimNic.rdsar_lo]
			ret
		elseif off == rtl.REG_RDSAR_HI then
			r0:32 = mem32[sim + SimNic.rdsar_hi]
			ret
		end
		r0 = 0
		ret
	end

sim_write8:
	do
		let sim_s @ abi.s0
		let sim @ abi.arg0, off @ abi.arg1, val @ abi.arg2, t0 @ abi.t0

		frame save abi.lr, abi.s0, align 16
			sim_s := sim
			val &= 0xff
			if off == rtl.REG_CHIP_CMD then
				mem32[sim_s + SimNic.chip_cmd] = val:32
				t0 := val
				t0 &= rtl.CMD_RESET
				if t0 ~= 0 then
					t0 = 2
					mem32[sim_s + SimNic.reset_ticks] = t0:32
					t0:32 = mem32[sim_s + SimNic.reset_count]
					t0 += 1
					mem32[sim_s + SimNic.reset_count] = t0:32
				end
			elseif off == rtl.REG_CFG9346 then
				mem32[sim_s + SimNic.cfg9346] = val:32
				if val == rtl.CFG9346_UNLOCK then
					t0 = 1
					mem32[sim_s + SimNic.cfg9346_unlocked] = t0:32
					t0:32 = mem32[sim_s + SimNic.cfg9346_unlock_cnt]
					t0 += 1
					mem32[sim_s + SimNic.cfg9346_unlock_cnt] = t0:32
				elseif val == rtl.CFG9346_LOCK then
					t0 = 0
					mem32[sim_s + SimNic.cfg9346_unlocked] = t0:32
					t0:32 = mem32[sim_s + SimNic.cfg9346_lock_cnt]
					t0 += 1
					mem32[sim_s + SimNic.cfg9346_lock_cnt] = t0:32
				end
			elseif off == rtl.REG_MAX_TX_PKT_SIZE then
				t0:32 = mem32[sim_s + SimNic.cfg9346_unlocked]
				if t0 == 0 then
					t0:32 = mem32[sim_s + SimNic.cfg9346_violations]
					t0 += 1
					mem32[sim_s + SimNic.cfg9346_violations] = t0:32
				end
				mem32[sim_s + SimNic.max_tx_pkt_size] = val:32
			elseif off == rtl.REG_TPPOLL then
				t0:32 = mem32[sim_s + SimNic.tppoll_8168_cnt]
				t0 += 1
				mem32[sim_s + SimNic.tppoll_8168_cnt] = t0:32
				t0 := val
				t0 &= rtl.TPPOLL_NPQ_8168
				if t0 ~= 0 then
					sim := sim_s
					invoke sim_process_tx_dma
				end
			end
		end
		ret
	end

sim_write16:
	do
		let sim_s @ abi.s0
		let sim @ abi.arg0, off @ abi.arg1, val @ abi.arg2, t0 @ abi.t0, t1 @ abi.t1

		frame save abi.lr, abi.s0, align 16
			sim_s := sim
			val &= 0xffff
			if off == rtl.REG_IMR_8168 then
				mem32[sim_s + SimNic.imr_val] = val:32
				t0:32 = mem32[sim_s + SimNic.imr16_writes]
				t0 += 1
				mem32[sim_s + SimNic.imr16_writes] = t0:32
			elseif off == rtl.REG_ISR_8168 then
				t0:32 = mem32[sim_s + SimNic.isr_val]
				t1 := val
				t1:32 = ~t1:32
				t0 &= t1
				mem32[sim_s + SimNic.isr_val] = t0:32
			elseif off == rtl.REG_CPLUS_CMD then
				t0:32 = mem32[sim_s + SimNic.cfg9346_unlocked]
				if t0 == 0 then
					t0:32 = mem32[sim_s + SimNic.cfg9346_violations]
					t0 += 1
					mem32[sim_s + SimNic.cfg9346_violations] = t0:32
				end
				mem32[sim_s + SimNic.cplus_cmd] = val:32
			elseif off == rtl.REG_RX_MAX_SIZE then
				t0:32 = mem32[sim_s + SimNic.cfg9346_unlocked]
				if t0 == 0 then
					t0:32 = mem32[sim_s + SimNic.cfg9346_violations]
					t0 += 1
					mem32[sim_s + SimNic.cfg9346_violations] = t0:32
				end
				mem32[sim_s + SimNic.rx_max_size] = val:32
			elseif off == rtl.REG_INTR_MITIGATE then
				mem32[sim_s + SimNic.intr_mitigate] = val:32
			elseif off == rtl.REG_TPPOLL_8125 then
				t0:32 = mem32[sim_s + SimNic.tppoll_8125_cnt]
				t0 += 1
				mem32[sim_s + SimNic.tppoll_8125_cnt] = t0:32
				t0 := val
				t0 &= rtl.TPPOLL_NPQ_8125
				if t0 ~= 0 then
					sim := sim_s
					invoke sim_process_tx_dma
				end
			end
		end
		ret
	end

sim_write32:
	do
		let sim @ abi.arg0, off @ abi.arg1, val @ abi.arg2, t0 @ abi.t0, t1 @ abi.t1

		movi @t0, 0xffffffff
		val &= t0
		if off == rtl.REG_MAR0 then
			mem32[sim + SimNic.mar0] = val:32
			ret
		elseif off == rtl.REG_MAR4 then
			mem32[sim + SimNic.mar4] = val:32
			ret
		elseif off == rtl.REG_TNPDS_LO then
			t0:32 = mem32[sim + SimNic.cfg9346_unlocked]
			if t0 == 0 then
				t0:32 = mem32[sim + SimNic.cfg9346_violations]
				t0 += 1
				mem32[sim + SimNic.cfg9346_violations] = t0:32
			end
			mem32[sim + SimNic.tnpds_lo] = val:32
			ret
		elseif off == rtl.REG_TNPDS_HI then
			t0:32 = mem32[sim + SimNic.cfg9346_unlocked]
			if t0 == 0 then
				t0:32 = mem32[sim + SimNic.cfg9346_violations]
				t0 += 1
				mem32[sim + SimNic.cfg9346_violations] = t0:32
			end
			mem32[sim + SimNic.tnpds_hi] = val:32
			ret
		elseif off == rtl.REG_RDSAR_LO then
			t0:32 = mem32[sim + SimNic.cfg9346_unlocked]
			if t0 == 0 then
				t0:32 = mem32[sim + SimNic.cfg9346_violations]
				t0 += 1
				mem32[sim + SimNic.cfg9346_violations] = t0:32
			end
			mem32[sim + SimNic.rdsar_lo] = val:32
			ret
		elseif off == rtl.REG_RDSAR_HI then
			t0:32 = mem32[sim + SimNic.cfg9346_unlocked]
			if t0 == 0 then
				t0:32 = mem32[sim + SimNic.cfg9346_violations]
				t0 += 1
				mem32[sim + SimNic.cfg9346_violations] = t0:32
			end
			mem32[sim + SimNic.rdsar_hi] = val:32
			ret
		elseif off == rtl.REG_IMR0_8125 then
			mem32[sim + SimNic.imr_val] = val:32
			t0:32 = mem32[sim + SimNic.imr32_writes]
			t0 += 1
			mem32[sim + SimNic.imr32_writes] = t0:32
			ret
		elseif off == rtl.REG_ISR0_8125 then
			t0:32 = mem32[sim + SimNic.isr_val]
			t1 := val
			t1:32 = ~t1:32
			t0 &= t1
			mem32[sim + SimNic.isr_val] = t0:32
			ret
		elseif off == rtl.REG_TX_CONFIG then
			mem32[sim + SimNic.last_tx_cfg_wr] = val:32
			t0:32 = mem32[sim + SimNic.xid]
			t0 <<= rtl.XID_SHIFT
			movi @t1, rtl.TX_CONFIG_INIT
			t1 &= val
			t0 |= t1
			mem32[sim + SimNic.tx_config] = t0:32
			ret
		elseif off == rtl.REG_RX_CONFIG then
			mem32[sim + SimNic.rx_config] = val:32
			ret
		elseif off == rtl.REG_PHYAR then
			t0 := val
			t0 >>= 16
			t0 &= 0x1f
			movi @t1, rtl.PHYAR_WRITE_FLAG
			t1 &= val
			if t1 ~= 0 then
				t1:32 = mem32[sim + SimNic.phyar_writes]
				t1 += 1
				mem32[sim + SimNic.phyar_writes] = t1:32
				t1 := sim
				t1 += SimNic.phy_regs
				mem16[t1 + t0 * 2] = val
				movi @t1, 0x7fffffff
				val &= t1
				mem32[sim + SimNic.phyar_reg] = val:32
			else
				t1:32 = mem32[sim + SimNic.phyar_reads]
				t1 += 1
				mem32[sim + SimNic.phyar_reads] = t1:32
				t1 := sim
				t1 += SimNic.phy_regs
				t0 = mem16[t1 + t0 * 2]
				movi @t1, rtl.PHYAR_WRITE_FLAG
				t0 |= t1
				mem32[sim + SimNic.phyar_reg] = t0:32
			end
			ret
		elseif off == rtl.REG_GPHY_OCP then
			t0 := val
			t0 >>= 15
			movi @t1, 0xfffe
			t0 &= t1
			movi @t1, rtl.GPHY_OCP_WRITE_FLAG
			t1 &= val
			if t1 ~= 0 then
				t1:32 = mem32[sim + SimNic.ocp_writes]
				t1 += 1
				mem32[sim + SimNic.ocp_writes] = t1:32
				movi @t1, rtl.GPHY_OCP_AN_10G_CTL
				if t0 == t1 then
					t1 := val
					t1 &= 0xffff
					mem32[sim + SimNic.ocp_a5d4] = t1:32
				else
					movi @t1, rtl.GPHY_OCP_MII_BASE
					if t0 >=u t1 then
						t0 -= t1
						t0 >>= 1
						if t0 <u 32 then
							t1 := sim
							t1 += SimNic.phy_regs
							mem16[t1 + t0 * 2] = val
						end
					end
				end
				movi @t1, 0x7fffffff
				val &= t1
				mem32[sim + SimNic.gphy_ocp_reg] = val:32
			else
				t1:32 = mem32[sim + SimNic.ocp_reads]
				t1 += 1
				mem32[sim + SimNic.ocp_reads] = t1:32
				movi @t1, rtl.GPHY_OCP_AN_10G_CTL
				if t0 == t1 then
					t0:32 = mem32[sim + SimNic.ocp_a5d4]
				else
					movi @t1, rtl.GPHY_OCP_MII_BASE
					if t0 >=u t1 then
						t0 -= t1
						t0 >>= 1
						if t0 <u 32 then
							t1 := sim
							t1 += SimNic.phy_regs
							t0 = mem16[t1 + t0 * 2]
						else
							t0 = 0
						end
					else
						t0 = 0
					end
				end
				t0 &= 0xffff
				movi @t1, rtl.GPHY_OCP_WRITE_FLAG
				t0 |= t1
				mem32[sim + SimNic.gphy_ocp_reg] = t0:32
			end
			ret
		end
		ret
	end

sim_sleep_ns:
	do
		let sim @ abi.arg0, dt @ abi.arg1, t0 @ abi.t0
		t0 = mem64[sim + SimNic.clock_ticks]
		t0 += dt
		mem64[sim + SimNic.clock_ticks] = t0
		t0:32 = mem32[sim + SimNic.sleep_cnt]
		t0 += 1
		mem32[sim + SimNic.sleep_cnt] = t0:32
		ret
	end

sim_clock_ns:
	do
		let sim @ abi.arg0, r0 @ abi.ret0
		r0 = mem64[sim + SimNic.clock_ticks]
		ret
	end

sim_dma_sync:
	do
		let sim @ abi.arg0, t0 @ abi.t0
		t0:32 = mem32[sim + SimNic.dma_sync_cnt]
		t0 += 1
		mem32[sim + SimNic.dma_sync_cnt] = t0:32
		ret
	end

sim_barrier:
	do
		ret
	end

sim_setup_chip:
	do
		let arena_s @ abi.s0, xid_s @ abi.s1, mlo_s @ abi.s2, mhi_s @ abi.s3, pst_s @ abi.s4
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, t0 @ abi.t0, t1 @ abi.t1

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(i: u64), align 16
			arena_s := a0
			xid_s := a1
			mlo_s := a2
			mhi_s := a3
			pst_s := a4

			a0 := arena_s
			movi @a1, SimArena.SIZE
			invoke mem.zero

			t0 := arena_s
			movi @t1, SimArena.ops
			t0 += t1
			addr @t1, sim_read8
			mem64[t0 + rtl.RtlOps.read8] = t1
			addr @t1, sim_read16
			mem64[t0 + rtl.RtlOps.read16] = t1
			addr @t1, sim_read32
			mem64[t0 + rtl.RtlOps.read32] = t1
			addr @t1, sim_write8
			mem64[t0 + rtl.RtlOps.write8] = t1
			addr @t1, sim_write16
			mem64[t0 + rtl.RtlOps.write16] = t1
			addr @t1, sim_write32
			mem64[t0 + rtl.RtlOps.write32] = t1
			addr @t1, sim_sleep_ns
			mem64[t0 + rtl.RtlOps.sleep_ns] = t1
			addr @t1, sim_clock_ns
			mem64[t0 + rtl.RtlOps.clock_ns] = t1
			addr @t1, sim_dma_sync
			mem64[t0 + rtl.RtlOps.dma_sync] = t1
			addr @t1, sim_barrier
			mem64[t0 + rtl.RtlOps.barrier] = t1

			t0 = 0
			mem64[stack + frame.i] = t0
			while t0 <u rtl.NRX do
				a0 := t0
				a1 := arena_s
				movi @t1, SimArena.rx_iova
				a1 += t1
				movi @t1, 0x120100000
				a2 := a0
				a2 <<= 11
				t1 += a2
				mem64[a1 + a0 * 8] = t1

				a1 := arena_s
				movi @t1, SimArena.tx_iova
				a1 += t1
				movi @t1, 0x120200000
				t1 += a2
				mem64[a1 + a0 * 8] = t1

				t0 = mem64[stack + frame.i]
				t0 += 1
				mem64[stack + frame.i] = t0
			end

			t0 := arena_s
			movi @t1, SimArena.sim
			t0 += t1
			mem64[t0 + SimNic.arena_ptr] = arena_s
			mem32[t0 + SimNic.xid] = xid_s:32
			t1 := xid_s
			t1 <<= rtl.XID_SHIFT
			mem32[t0 + SimNic.tx_config] = t1:32
			mem32[t0 + SimNic.mac_lo] = mlo_s:32
			mem32[t0 + SimNic.mac_hi] = mhi_s:32
			mem32[t0 + SimNic.phy_status] = pst_s:32
			t1 = mii.BMCR_PDOWN
			mem16[t0 + SimNic.phy_regs + mii.BMCR * 2] = t1
			t1 = 0x796d
			mem16[t0 + SimNic.phy_regs + mii.BMSR * 2] = t1
			t1 = 0x00ff
			mem32[t0 + SimNic.isr_val] = t1:32
			if xid_s >=u rtl.XID_8125_MIN then
				t1 = 1
				mem32[t0 + SimNic.is_8125_class] = t1:32
			end

			t0 := arena_s
			movi @t1, SimArena.rtl_state
			t0 += t1

			a0 := arena_s
			movi @t1, SimArena.ops
			a0 += t1
			mem64[t0 + rtl.RtlState.ops] = a0

			a0 := arena_s
			movi @t1, SimArena.sim
			a0 += t1
			mem64[t0 + rtl.RtlState.io_ctx] = a0

			a0 := arena_s
			movi @t1, SimArena.rx_ring
			a0 += t1
			mem64[t0 + rtl.RtlState.rx_ring_va] = a0
			movi @a0, 0x120000100
			mem64[t0 + rtl.RtlState.rx_ring_iova] = a0

			a0 := arena_s
			movi @t1, SimArena.tx_ring
			a0 += t1
			mem64[t0 + rtl.RtlState.tx_ring_va] = a0
			movi @a0, 0x120000800
			mem64[t0 + rtl.RtlState.tx_ring_iova] = a0

			a0 := arena_s
			movi @t1, SimArena.rx_bufs
			a0 += t1
			mem64[t0 + rtl.RtlState.rx_buf_va] = a0

			a0 := arena_s
			movi @t1, SimArena.tx_bufs
			a0 += t1
			mem64[t0 + rtl.RtlState.tx_buf_va] = a0

			a0 := arena_s
			movi @t1, SimArena.rx_iova
			a0 += t1
			mem64[t0 + rtl.RtlState.rx_buf_iova_ptr] = a0

			a0 := arena_s
			movi @t1, SimArena.tx_iova
			a0 += t1
			mem64[t0 + rtl.RtlState.tx_buf_iova_ptr] = a0
		end
		ret
	end

sim_inject_rx:
	do
		let arena_s @ abi.s0, sim_s @ abi.s1, idx_s @ abi.s2, desc_s @ abi.s3, plen_s @ abi.s4
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(src_p: u64, csum: u64), align 16
			arena_s := a0
			mem64[stack + frame.src_p] = a1
			plen_s := a2
			mem64[stack + frame.csum] = a3

			sim_s := arena_s
			movi @t0, SimArena.sim
			sim_s += t0

			idx_s:32 = mem32[sim_s + SimNic.hw_rx_idx]
			idx_s &= rtl.RING_MASK
			desc_s := arena_s
			movi @t0, SimArena.rx_ring
			desc_s += t0
			t0 := idx_s
			t0 <<= 4
			desc_s += t0

			t0:32 = mem32[desc_s + rtl.RtlDesc.opts1]
			movi @t1, rtl.DESC_OWN
			t1 &= t0
			if t1 == 0 then
				r0 = 1
				goto .done
			end

			a0 := arena_s
			movi @t0, SimArena.rx_bufs
			a0 += t0
			t0 := idx_s
			t0 <<= 11
			a0 += t0
			a1 = mem64[stack + frame.src_p]
			a2 := plen_s
			invoke mem.copy

			t0 := arena_s
			movi @t1, SimArena.rx_bufs
			t0 += t1
			t1 := idx_s
			t1 <<= 11
			t0 += t1
			t0 += plen_s
			movi @t1, 0xefbeadde
			mem32[t0] = t1:32

			movi @t0, rtl.DESC_FS_LS
			t1 = mem64[stack + frame.csum]
			t0 |= t1
			t1 := plen_s
			t1 += rtl.FCS_BYTES
			t0 |= t1
			if idx_s == rtl.RING_MASK then
				movi @t1, rtl.DESC_EOR
				t0 |= t1
			end
			mem32[desc_s + rtl.RtlDesc.opts1] = t0:32

			t0:32 = mem32[sim_s + SimNic.isr_val]
			t0 |= rtl.IRQ_RX_OK
			mem32[sim_s + SimNic.isr_val] = t0:32

			idx_s += 1
			idx_s &= rtl.RING_MASK
			mem32[sim_s + SimNic.hw_rx_idx] = idx_s:32
			r0 = 0
		.done:
		end
		ret
	end

sim_inject_rx_raw:
	do
		let arena @ abi.arg0, opts_fl @ abi.arg1, rlen @ abi.arg2
		let r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1, a3 @ abi.arg3, a4 @ abi.arg4

		t0 := arena
		movi @t1, SimArena.sim
		t0 += t1
		a3:32 = mem32[t0 + SimNic.hw_rx_idx]
		a3 &= rtl.RING_MASK

		t1 := arena
		movi @a4, SimArena.rx_ring
		t1 += a4
		a4 := a3
		a4 <<= 4
		t1 += a4

		a4:32 = mem32[t1 + rtl.RtlDesc.opts1]
		movi @r0, rtl.DESC_OWN
		a4 &= r0
		if a4 == 0 then
			r0 = 1
			ret
		end

		a4 := opts_fl
		a4 |= rlen
		if a3 == rtl.RING_MASK then
			movi @r0, rtl.DESC_EOR
			a4 |= r0
		end
		mem32[t1 + rtl.RtlDesc.opts1] = a4:32

		a3 += 1
		a3 &= rtl.RING_MASK
		mem32[t0 + SimNic.hw_rx_idx] = a3:32
		r0 = 0
		ret
	end

test_mii:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4
		let r0 @ abi.ret0, t0 @ abi.t0

		frame save abi.lr, align 16
			// Link down -> 0
			a0 = 0x7969 // BMSR_LSTATUS = 0
			a1 = 0x01e1
			a2 = 0x01e1
			a3 = 0x0200
			a4 = 0x0800
			invoke mii.decode_link_mbps
			if r0 ~= 0 then
				a0 = 10
				invoke fail
			end

			// 1000BASE-T FD (with high garbage bits masked)
			movi @a0, 0xdead796d
			a1 = 0x01e1
			a2 = 0x01e1
			a3 = mii.GBCR_1000FULL
			a4 = mii.GBSR_LP_1000FULL
			invoke mii.decode_link_mbps
			movi @t0, 1000
			if r0 ~= t0 then
				a0 = 11
				invoke fail
			end

			// 100BASE-TX FD
			a0 = mii.BMSR_LSTATUS
			a1 = mii.ADVERTISE_100FULL | mii.ADVERTISE_10FULL
			a2 = mii.ADVERTISE_100FULL
			a3 = 0
			a4 = 0
			invoke mii.decode_link_mbps
			if r0 ~= 100 then
				a0 = 12
				invoke fail
			end

			// 10BASE-T HD
			a0 = mii.BMSR_LSTATUS
			a1 = mii.ADVERTISE_10HALF
			a2 = mii.ADVERTISE_10HALF
			a3 = 0
			a4 = 0
			invoke mii.decode_link_mbps
			if r0 ~= 10 then
				a0 = 13
				invoke fail
			end

			// Clause 45 MMD: 2.5G, 5G, 10G, and asymmetric mismatch -> 0
			a0 = mii.MMD_ADV_2500
			a1 = mii.MMD_LP_2500
			invoke mii.decode_mmd_mbps
			movi @t0, 2500
			if r0 ~= t0 then
				a0 = 14
				invoke fail
			end

			a0 = mii.MMD_ADV_5000 | mii.MMD_ADV_2500
			a1 = mii.MMD_LP_5000 | mii.MMD_LP_2500
			invoke mii.decode_mmd_mbps
			movi @t0, 5000
			if r0 ~= t0 then
				a0 = 15
				invoke fail
			end

			movi @a0, mii.MMD_ADV_10000 | mii.MMD_ADV_5000
			movi @a1, mii.MMD_LP_10000 | mii.MMD_LP_5000
			invoke mii.decode_mmd_mbps
			movi @t0, 10000
			if r0 ~= t0 then
				a0 = 16
				invoke fail
			end

			a0 = mii.MMD_ADV_5000
			a1 = mii.MMD_LP_2500
			invoke mii.decode_mmd_mbps
			if r0 ~= 0 then
				a0 = 17
				invoke fail
			end

			// Duplex priority: 1000HD beats 100FD -> false (0)
			a0 = mii.ADVERTISE_100FULL
			a1 = mii.ADVERTISE_100FULL
			a2 = mii.GBCR_1000HALF
			a3 = mii.GBSR_LP_1000HALF
			invoke mii.decode_full_duplex
			if r0 ~= 0 then
				a0 = 18
				invoke fail
			end

			// 1000FD -> true (1)
			a0 = 0
			a1 = 0
			a2 = mii.GBCR_1000FULL
			a3 = mii.GBSR_LP_1000FULL
			invoke mii.decode_full_duplex
			if r0 ~= 1 then
				a0 = 19
				invoke fail
			end

			// 10FD -> true (1)
			a0 = mii.ADVERTISE_10FULL
			a1 = mii.ADVERTISE_10FULL
			a2 = 0
			a3 = 0
			invoke mii.decode_full_duplex
			if r0 ~= 1 then
				a0 = 20
				invoke fail
			end
		end
		ret
	end

test_e1000e:
	do
		let i_s @ abi.s0, arena_s @ abi.s1
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1

		frame save abi.lr, abi.s0, abi.s1, align 16
			arena_s := a0

			// Verify all 3 82574-family IDs
			i_s = 0
			while i_s <u 3 do
				addr @t0, e1000e_82574_ids
				a0 = mem16[t0 + i_s * 2]
				invoke e1000e.classify_pci_id
				if r0 ~= e1000e.FAMILY_82574 then
					a0 = 30
					invoke fail
				end
				addr @t0, e1000e_82574_ids
				a0 = mem16[t0 + i_s * 2]
				invoke e1000e.is_82574_family
				if r0 ~= 1 then
					a0 = 31
					invoke fail
				end
				i_s += 1
			end

			// Verify all 49 PCH-family IDs (total 52 Intel e1000e PCI IDs!)
			i_s = 0
			while i_s <u 49 do
				addr @t0, e1000e_pch_ids
				a0 = mem16[t0 + i_s * 2]
				invoke e1000e.classify_pci_id
				if r0 ~= e1000e.FAMILY_PCH then
					a0 = 32
					invoke fail
				end
				addr @t0, e1000e_pch_ids
				a0 = mem16[t0 + i_s * 2]
				invoke e1000e.is_82574_family
				if r0 ~= 0 then
					a0 = 33
					invoke fail
				end
				i_s += 1
			end

			// Negative / high-bit-masked checks
			movi @a0, 0xbeef10d3
			invoke e1000e.classify_pci_id
			if r0 ~= e1000e.FAMILY_82574 then
				a0 = 34
				invoke fail
			end
			movi @a0, 0x10d4
			invoke e1000e.classify_pci_id
			if r0 ~= e1000e.FAMILY_NONE then
				a0 = 35
				invoke fail
			end

			// MDIC read/write command builders
			a0 = 1
			a1 = 2
			invoke e1000e.mdic_read_cmd
			movi @t0, 0x08220000
			if r0 ~= t0 then
				a0 = 36
				invoke fail
			end

			a0 = 2
			a1 = 0
			movi @a2, 0x1200
			invoke e1000e.mdic_write_cmd
			movi @t0, 0x04401200
			if r0 ~= t0 then
				a0 = 37
				invoke fail
			end

			// LegacyTxDesc fill + null pointer no-op
			a0 = 0
			a1 = 0x1234
			a2 = 64
			a3 = e1000e.TXD_CMD_SEND
			invoke e1000e.tx_desc_fill

			a0 := arena_s
			movi @t0, SimArena.e_tx_desc
			a0 += t0
			movi @a1, 0x123456789abc
			a2 = 1514
			a3 = e1000e.TXD_CMD_SEND
			invoke e1000e.tx_desc_fill

			t0 := arena_s
			movi @t1, SimArena.e_tx_desc
			t0 += t1
			t1 = mem64[t0 + e1000e.LegacyTxDesc.addr]
			movi @a0, 0x123456789abc
			if t1 ~= a0 then
				a0 = 38
				invoke fail
			end
			t1 = mem16[t0 + e1000e.LegacyTxDesc.length]
			if t1 ~= 1514 then
				a0 = 39
				invoke fail
			end
			t1 = mem8[t0 + e1000e.LegacyTxDesc.cmd]
			if t1 ~= e1000e.TXD_CMD_SEND then
				a0 = 40
				invoke fail
			end
		end
		ret
	end

test_igb:
	do
		let i_s @ abi.s0, arena_s @ abi.s1
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1

		frame save abi.lr, abi.s0, abi.s1, align 16
			arena_s := a0

			// 1GbE igb IDs
			i_s = 0
			while i_s <u 19 do
				addr @t0, igb_1g_ids
				a0 = mem16[t0 + i_s * 2]
				invoke igb.classify_pci_id
				if r0 ~= igb.FAMILY_IGB_1G then
					a0 = 50
					invoke fail
				end
				i_s += 1
			end

			// 2.5GbE igc IDs
			i_s = 0
			while i_s <u 16 do
				addr @t0, igc_2500_ids
				a0 = mem16[t0 + i_s * 2]
				invoke igb.classify_pci_id
				if r0 ~= igb.FAMILY_IGC_2500 then
					a0 = 51
					invoke fail
				end
				i_s += 1
			end

			// Unsupported ID
			movi @a0, 0x8168
			invoke igb.classify_pci_id
			if r0 ~= igb.FAMILY_NONE then
				a0 = 52
				invoke fail
			end

			// AdvTxDesc fill + null pointer no-op
			a0 = 0
			a1 = 0x1000
			a2 = 64
			movi @a3, igb.TXD_ADV_CMD_FLAGS
			invoke igb.adv_tx_desc_fill

			a0 := arena_s
			movi @t0, SimArena.i_tx_desc
			a0 += t0
			movi @a1, 0x200001000
			a2 = 256
			movi @a3, igb.TXD_ADV_CMD_FLAGS
			invoke igb.adv_tx_desc_fill

			t0 := arena_s
			movi @t1, SimArena.i_tx_desc
			t0 += t1
			t1:32 = mem32[t0 + igb.AdvTxDesc.cmd_type_len]
			movi @a0, igb.TXD_ADV_CMD_FLAGS | 256
			if t1 ~= a0 then
				a0 = 53
				invoke fail
			end
			t1:32 = mem32[t0 + igb.AdvTxDesc.olinfo_status]
			movi @a0, 256 << 14
			if t1 ~= a0 then
				a0 = 54
				invoke fail
			end

			// AdvRxWbDesc done & len + null pointer checks
			a0 = 0
			invoke igb.adv_rx_wb_done
			if r0 ~= 0 then
				a0 = 55
				invoke fail
			end
			a0 = 0
			invoke igb.adv_rx_wb_len
			if r0 ~= 0 then
				a0 = 56
				invoke fail
			end

			t0 := arena_s
			movi @t1, SimArena.i_rx_wb
			t0 += t1
			t1 = 0
			mem32[t0 + igb.AdvRxWbDesc.status_error] = t1:32
			a0 := t0
			invoke igb.adv_rx_wb_done
			if r0 ~= 0 then
				a0 = 57
				invoke fail
			end

			t0 := arena_s
			movi @t1, SimArena.i_rx_wb
			t0 += t1
			t1 = igb.DESC_STAT_DD | igb.DESC_STAT_EOP
			mem32[t0 + igb.AdvRxWbDesc.status_error] = t1:32
			t1 = 512
			mem16[t0 + igb.AdvRxWbDesc.length] = t1
			a0 := t0
			invoke igb.adv_rx_wb_done
			if r0 ~= 1 then
				a0 = 58
				invoke fail
			end
			a0 := arena_s
			movi @t1, SimArena.i_rx_wb
			a0 += t1
			invoke igb.adv_rx_wb_len
			if r0 ~= 512 then
				a0 = 59
				invoke fail
			end

			// status_speed_mbps: link down, 10, 100, 1000, 2500 on igc vs 1000 on igb
			a0 = 0
			a1 = 1
			invoke igb.status_speed_mbps
			if r0 ~= 0 then
				a0 = 60
				invoke fail
			end

			a0 = igb.STATUS_LU
			a1 = 0
			invoke igb.status_speed_mbps
			if r0 ~= 10 then
				a0 = 61
				invoke fail
			end

			a0 = igb.STATUS_LU | (1 << 6)
			a1 = 0
			invoke igb.status_speed_mbps
			if r0 ~= 100 then
				a0 = 62
				invoke fail
			end

			a0 = igb.STATUS_LU | (2 << 6)
			a1 = 0
			invoke igb.status_speed_mbps
			movi @t0, 1000
			if r0 ~= t0 then
				a0 = 63
				invoke fail
			end

			movi @a0, igb.STATUS_LU | igb.STATUS_SPEED_2500 | (2 << 6)
			a1 = 1
			invoke igb.status_speed_mbps
			movi @t0, 2500
			if r0 ~= t0 then
				a0 = 64
				invoke fail
			end

			movi @a0, igb.STATUS_LU | igb.STATUS_SPEED_2500 | (2 << 6)
			a1 = 0
			invoke igb.status_speed_mbps
			movi @t0, 1000
			if r0 ~= t0 then
				a0 = 65
				invoke fail
			end
			// Only bit 0 of a dirty bool is meaningful.
			movi @a0, igb.STATUS_LU | igb.STATUS_SPEED_2500 | (2 << 6)
			movi @a1, 0x100000002
			invoke igb.status_speed_mbps
			movi @t0, 1000
			if r0 ~= t0 then
				a0 = 199
				invoke fail
			end
		end
		ret
	end

test_r8169:
	do
		let arena_s @ abi.s0, st_s @ abi.s1, sim_s @ abi.s2, i_s @ abi.s3, flen_s @ abi.s4
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4
		let r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			arena_s := a0
			st_s := arena_s
			movi @t0, SimArena.rtl_state
			st_s += t0
			sim_s := arena_s
			movi @t0, SimArena.sim
			sim_s += t0

			// 1. PCI ID & XID classifiers + null multicast_hash_bit
			movi @a0, rtl.PCI_DEV_RTL8168
			invoke rtl.classify_pci_id
			if r0 ~= rtl.FAMILY_8168 then
				a0 = 70
				invoke fail
			end
			movi @a0, rtl.PCI_DEV_RTL8125
			invoke rtl.classify_pci_id
			if r0 ~= rtl.FAMILY_8125 then
				a0 = 71
				invoke fail
			end
			movi @a0, rtl.PCI_DEV_RTL8126
			invoke rtl.classify_pci_id
			if r0 ~= rtl.FAMILY_8126 then
				a0 = 72
				invoke fail
			end
			movi @a0, 0x9999
			invoke rtl.classify_pci_id
			if r0 ~= rtl.FAMILY_NONE then
				a0 = 73
				invoke fail
			end

			movi @a0, (0x2c1 << 20)
			invoke rtl.classify_txconfig_xid
			if r0 ~= rtl.GEN_8168_LEGACY then
				a0 = 74
				invoke fail
			end
			movi @a0, (0x541 << 20)
			invoke rtl.classify_txconfig_xid
			if r0 ~= rtl.GEN_8168_OCP then
				a0 = 75
				invoke fail
			end
			movi @a0, (0x641 << 20)
			invoke rtl.classify_txconfig_xid
			if r0 ~= rtl.GEN_8125 then
				a0 = 76
				invoke fail
			end
			movi @a0, (0x649 << 20)
			invoke rtl.classify_txconfig_xid
			if r0 ~= rtl.GEN_8126 then
				a0 = 77
				invoke fail
			end
			movi @a0, 0xffffffff
			invoke rtl.classify_txconfig_xid
			if r0 ~= rtl.GEN_UNKNOWN then
				a0 = 78
				invoke fail
			end

			a0 = 0
			invoke rtl.multicast_hash_bit
			if r0 ~= 0 then
				a0 = 79
				invoke fail
			end
			addr @a0, test_mcast_mac
			invoke rtl.multicast_hash_bit
			if r0 >=u 64 then
				a0 = 80
				invoke fail
			end

			// 2. Misaligned RDSAR rejected by init
			a0 := arena_s
			movi @a1, 0x541
			movi @a2, 0x04030201
			movi @a3, 0x0605
			a4 = rtl.PHY_ST_LINK_UP | rtl.PHY_ST_1000M | rtl.PHY_ST_FULL_DUP
			invoke sim_setup_chip

			movi @t0, 0x120000110
			mem64[st_s + rtl.RtlState.rx_ring_iova] = t0
			a0 := st_s
			invoke rtl.init
			t0 = rtl.ERR_INVAL
			if r0 ~= t0 then
				a0 = 81
				invoke fail
			end

			// 3. RTL8168H (XID 0x541): init, Cfg9346 strict lock, 1G speed, 70x TX/RX EOR wrap, handle_irq, quiesce
			a0 := arena_s
			movi @a1, 0x541
			movi @a2, 0x04030201
			movi @a3, 0x0605
			a4 = rtl.PHY_ST_LINK_UP | rtl.PHY_ST_1000M | rtl.PHY_ST_FULL_DUP
			invoke sim_setup_chip

			a0 := st_s
			invoke rtl.init
			if r0 ~= rtl.STATUS_OK then
				a0 = 82
				invoke fail
			end

			t0:32 = mem32[sim_s + SimNic.cfg9346_violations]
			if t0 ~= 0 then
				a0 = 83
				invoke fail
			end
			t0:32 = mem32[sim_s + SimNic.cfg9346_unlocked]
			if t0 ~= 0 then
				a0 = 84
				invoke fail
			end

			a0 := st_s
			invoke rtl.read_link_speed
			movi @t0, 1000
			if r0 ~= t0 then
				a0 = 85
				invoke fail
			end

			// 70x TX + RX wrap past ring index 63 -> 0
			i_s = 0
			while i_s <u 70 do
				flen_s = 64
				flen_s += i_s
				t0 := arena_s
				movi @t1, SimArena.tx_frame_buf
				t0 += t1
				mem8[t0 + 0] = i_s
				mem8[t0 + 1] = flen_s

				a0 := st_s
				a1 := t0
				a2 := flen_s
				a3 = 0
				invoke rtl.tx_submit
				if r0 ~= rtl.STATUS_OK then
					a0 = 86
					invoke fail
				end

				a0 := arena_s
				a1 := arena_s
				movi @t1, SimArena.tx_frame_buf
				a1 += t1
				a2 := flen_s
				a3 = 0
				invoke sim_inject_rx
				if r0 ~= 0 then
					a0 = 87
					invoke fail
				end

				a0 := st_s
				a1 := arena_s
				movi @t1, SimArena.rx_frame_buf
				a1 += t1
				movi @a2, 2048
				invoke rtl.rx_poll
				if r0 ~= flen_s then
					a0 = 88
					invoke fail
				end

				t0 := arena_s
				movi @t1, SimArena.rx_frame_buf
				t0 += t1
				t1 = mem8[t0 + 0]
				if t1 ~= i_s then
					a0 = 89
					invoke fail
				end
				i_s += 1
			end

			t0:32 = mem32[sim_s + SimNic.eor_mismatch]
			if t0 ~= 0 then
				a0 = 90
				invoke fail
			end

			a0 := st_s
			invoke rtl.handle_irq
			t0 := r0
			movi @t1, rtl.IRQ_TX_OK | rtl.IRQ_RX_OK
			t0 &= t1
			if t0 == 0 then
				a0 = 91
				invoke fail
			end

			a0 := st_s
			invoke rtl.quiesce
			t0:32 = mem32[sim_s + SimNic.imr_val]
			if t0 ~= 0 then
				a0 = 92
				invoke fail
			end

			// 4. RTL8125B (XID 0x641, 2.5GbE, 32-bit IMR0/ISR0, TPPoll 0x90, TX v2 csum, RX csum + ERR_RANGE cap guard)
			a0 := arena_s
			movi @a1, 0x641
			movi @a2, 0x44332211
			movi @a3, 0x6655
			movi @a4, rtl.PHY_ST_LINK_UP | rtl.PHY_ST_2500M | rtl.PHY_ST_FULL_DUP
			invoke sim_setup_chip

			a0 := st_s
			invoke rtl.init
			if r0 ~= rtl.STATUS_OK then
				a0 = 93
				invoke fail
			end
			a0 := st_s
			invoke rtl.read_link_speed
			movi @t0, 2500
			if r0 ~= t0 then
				a0 = 94
				invoke fail
			end
			a0 := st_s
			a1 := arena_s
			movi @t0, SimArena.tx_frame_buf
			a1 += t0
			a2 = 128
			movi @a3, rtl.TX_V2_IPCS | rtl.TX_V2_TCPCS
			invoke rtl.tx_submit
			if r0 ~= rtl.STATUS_OK then
				a0 = 95
				invoke fail
			end
			t0:32 = mem32[sim_s + SimNic.tppoll_8125_cnt]
			if t0 ~= 1 then
				a0 = 96
				invoke fail
			end

			// Inject RX frame with TCP/IP good checksum and test out_cap < rlen -> ERR_RANGE without wedging
			a0 := arena_s
			a1 := arena_s
			movi @t0, SimArena.tx_frame_buf
			a1 += t0
			a2 = 128
			movi @a3, (1 << rtl.DESC_RX_PROTO_SHIFT)
			invoke sim_inject_rx
			a0 := st_s
			a1 := arena_s
			movi @t0, SimArena.rx_frame_buf
			a1 += t0
			a2 = 64
			invoke rtl.rx_poll
			t0 = rtl.ERR_RANGE
			if r0 ~= t0 then
				a0 = 97
				invoke fail
			end

			// 5. RTL8126A (XID 0x649, 5GbE, RxRES error frame recycled without wedging)
			a0 := arena_s
			movi @a1, 0x649
			movi @a2, 0x88776655
			movi @a3, 0xaabb
			movi @a4, rtl.PHY_ST_LINK_UP | rtl.PHY_ST_5000M | rtl.PHY_ST_FULL_DUP
			invoke sim_setup_chip

			a0 := st_s
			invoke rtl.init
			if r0 ~= rtl.STATUS_OK then
				a0 = 98
				invoke fail
			end
			a0 := st_s
			invoke rtl.read_link_speed
			movi @t0, 5000
			if r0 ~= t0 then
				a0 = 99
				invoke fail
			end

			a0 := arena_s
			movi @a1, rtl.DESC_FS_LS | rtl.DESC_RX_RES
			a2 = 64
			invoke sim_inject_rx_raw
			a0 := arena_s
			a1 := arena_s
			movi @t0, SimArena.tx_frame_buf
			a1 += t0
			a2 = 80
			a3 = 0
			invoke sim_inject_rx

			a0 := st_s
			a1 := arena_s
			movi @t0, SimArena.rx_frame_buf
			a1 += t0
			movi @a2, 2048
			invoke rtl.rx_poll
			if r0 ~= 80 then
				a0 = 100
				invoke fail
			end
			t0 = mem64[st_s + rtl.RtlState.rx_errors]
			if t0 ~= 1 then
				a0 = 101
				invoke fail
			end

			// 6. RTL8168E Legacy (XID 0x2C1, PHYAR 0x60 MDIO path)
			a0 := arena_s
			movi @a1, 0x2c1
			movi @a2, 0x11223344
			movi @a3, 0x5566
			a4 = rtl.PHY_ST_LINK_UP | rtl.PHY_ST_1000M
			invoke sim_setup_chip

			a0 := st_s
			invoke rtl.init
			if r0 ~= rtl.STATUS_OK then
				a0 = 102
				invoke fail
			end
			t0:32 = mem32[sim_s + SimNic.phyar_writes]
			if t0 == 0 then
				a0 = 103
				invoke fail
			end
			t0:32 = mem32[sim_s + SimNic.ocp_writes]
			if t0 ~= 0 then
				a0 = 104
				invoke fail
			end
		end
		ret
	end

run_all_tests:
	do
		let a0 @ abi.arg0, r0 @ abi.ret0
		frame save abi.lr, align 16
			invoke test_mii
			addr @a0, bss_base
			invoke test_e1000e
			addr @a0, bss_base
			invoke test_igb
			addr @a0, bss_base
			invoke test_r8169
			r0 = 0
		end
		ret
	end

align 4
e1000e_82574_ids:
	word 0x10d3, 0x10f6, 0x150c

e1000e_pch_ids:
	word 0x10ea, 0x1502, 0x1503
	word 0x153a, 0x153b
	word 0x1559, 0x155a, 0x15a0, 0x15a1, 0x15a2, 0x15a3
	word 0x156f, 0x1570
	word 0x15b7, 0x15b8, 0x15b9, 0x15ba, 0x15bb, 0x15bc, 0x15bd, 0x15be
	word 0x15d6, 0x15d7, 0x15d8, 0x15e3
	word 0x0d4c, 0x0d4d, 0x0d4e, 0x0d4f, 0x0d53, 0x0d55
	word 0x15f4, 0x15f5, 0x15f9, 0x15fa, 0x15fb, 0x15fc
	word 0x1a1c, 0x1a1d, 0x1a1e, 0x1a1f
	word 0x0dc5, 0x0dc6, 0x0dc7, 0x0dc8
	word 0x550a, 0x550b, 0x550c, 0x550d

igb_1g_ids:
	word 0x10c9, 0x10e6, 0x10e7, 0x10e8, 0x150a, 0x150d, 0x1518, 0x1526
	word 0x1521, 0x1522, 0x1523, 0x1524
	word 0x1533, 0x1536, 0x1537, 0x1538, 0x1539, 0x157b, 0x157c

igc_2500_ids:
	word 0x15f2, 0x15f3, 0x0d9f, 0x3100, 0x3101, 0x5502, 0x5503, 0x15f7, 0x15f8
	word 0x125b, 0x125c, 0x125d, 0x125e, 0x125f, 0x5504, 0x5505

test_mcast_mac:
	byte 0x01, 0x00, 0x5e, 0x00, 0x00, 0x01

emit crc32.rodata
emit crc32.text
emit mem.text
emit mii.text
emit rtl.text
emit e1000e.text
emit igb.text

align 4096
file_end:
bss_base:
EOF

"$SAPPHIRE" build --target sysv_x64 "$TMP/test_nic_rt.asm" -o "$TMP/test_nic_x64"
chmod +x "$TMP/test_nic_x64"
run_x64 "$TMP/test_nic_x64"
echo "PASS: sysv_x64 runtime test (MII + 52-ID e1000e + igb/igc + 4-profile r8169 MMIO/DMA simulator)!"

"$SAPPHIRE" build --target aapcs64 "$TMP/test_nic_rt.asm" -o "$TMP/test_nic_a64"
chmod +x "$TMP/test_nic_a64"
run_a64 "$TMP/test_nic_a64"
echo "PASS: aapcs64 (qemu-aarch64) runtime test (MII + 52-ID e1000e + igb/igc + 4-profile r8169 MMIO/DMA simulator)!"

echo "ALL std/hw/mii + std/hw/nic/{r8169,e1000e,igb} TESTS PASSED!"
