// std/hw/mii.asm — Layer 1: IEEE 802.3 Clause 22 MII & Clause 45 MMD PHY Definitions and Speed/Duplex Decoders
// Dependencies: none (genuinely freestanding, 0 bytes on import, pin-safe)
// Regions: text

module_version 1, 0, 0

// ---- IEEE 802.3 Clause 22 MII Register Addresses ----
BMCR    = 0x00 // Basic Mode Control Register
BMSR    = 0x01 // Basic Mode Status Register
PHYIDR1 = 0x02 // PHY Identifier 1
PHYIDR2 = 0x03 // PHY Identifier 2
ANAR    = 0x04 // Auto-Negotiation Advertisement
ANLPAR  = 0x05 // Auto-Negotiation Link Partner Ability
GBCR    = 0x09 // 1000BASE-T Control Register
GBSR    = 0x0a // 1000BASE-T Status Register
MMDCTRL = 0x0d // MMD Access Control Register (Clause 22 -> Clause 45 indirect)
MMDAD   = 0x0e // MMD Access Address/Data Register

// ---- BMCR (0x00) Bitfields ----
BMCR_SPEED1000 = 1 << 6
BMCR_CTST      = 1 << 7
BMCR_FULLDPLX  = 1 << 8
BMCR_ANRESTART = 1 << 9
BMCR_ISOLATE   = 1 << 10
BMCR_PDOWN     = 1 << 11
BMCR_ANENABLE  = 1 << 12
BMCR_SPEED100  = 1 << 13
BMCR_LOOPBACK  = 1 << 14
BMCR_RESET     = 1 << 15

// ---- BMSR (0x01) Bitfields ----
BMSR_ERCAP        = 1 << 0
BMSR_JCD          = 1 << 1
BMSR_LSTATUS      = 1 << 2
BMSR_ANEGCAPABLE  = 1 << 3
BMSR_RFAULT       = 1 << 4
BMSR_ANEGCOMPLETE = 1 << 5
BMSR_ESTATEN      = 1 << 8
BMSR_100HALF2     = 1 << 9
BMSR_100FULL2     = 1 << 10
BMSR_10HALF       = 1 << 11
BMSR_10FULL       = 1 << 12
BMSR_100HALF      = 1 << 13
BMSR_100FULL      = 1 << 14
BMSR_100BASE4     = 1 << 15

// ---- ANAR (0x04) & ANLPAR (0x05) Bitfields ----
ADVERTISE_CSMA       = 0x0001
ADVERTISE_10HALF     = 1 << 5
ADVERTISE_10FULL     = 1 << 6
ADVERTISE_100HALF    = 1 << 7
ADVERTISE_100FULL    = 1 << 8
ADVERTISE_100BASE4   = 1 << 9
ADVERTISE_PAUSE_CAP  = 1 << 10
ADVERTISE_PAUSE_ASYM = 1 << 11
ADVERTISE_10_100_ALL = ADVERTISE_CSMA | ADVERTISE_10HALF | ADVERTISE_10FULL | ADVERTISE_100HALF | ADVERTISE_100FULL

// ---- GBCR (0x09) & GBSR (0x0A) 1000BASE-T Bitfields ----
GBCR_1000HALF    = 1 << 8
GBCR_1000FULL    = 1 << 9
GBSR_LP_1000HALF = 1 << 10
GBSR_LP_1000FULL = 1 << 11

// ---- MMDCTRL (0x0D) Function Codes & Clause 45 AN MMD Addresses ----
MMDCTRL_ADDR       = 0x0000
MMDCTRL_DATA       = 0x4000
MMDCTRL_DATA_PI    = 0x8000
MMDCTRL_DATA_PI_WR = 0xc000

MMD_DEVAD_AN      = 7
MMD_AN_10GBT_CTRL = 32 // MMD 7.32: MultiGBASE-T AN Control
MMD_AN_10GBT_STAT = 33 // MMD 7.33: MultiGBASE-T AN Status

// ---- Clause 45 MMD 7.32 (AN_10GBT_CTRL) & 7.33 (AN_10GBT_STAT) 2.5G/5G/10GBASE-T Bits ----
MMD_ADV_2500  = 1 << 7  // 0x0080 (7.32 bit 7)
MMD_ADV_5000  = 1 << 8  // 0x0100 (7.32 bit 8)
MMD_ADV_10000 = 1 << 12 // 0x1000 (7.32 bit 12)

MMD_LP_2500  = 1 << 5  // 0x0020 (7.33 bit 5)
MMD_LP_5000  = 1 << 6  // 0x0040 (7.33 bit 6)
MMD_LP_10000 = 1 << 11 // 0x0800 (7.33 bit 11)

// hydro: function decode_link_mbps(bmsr: u16, anar: u16, anlpar: u16, gbcr: u16, gbsr: u16): u32
contract decode_link_mbps
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 0
	stack_net 0
end

// hydro: function decode_mmd_mbps(mmd_adv: u16, mmd_lp: u16): u32
contract decode_mmd_mbps
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 0
	stack_net 0
end

// hydro: function decode_full_duplex(anar: u16, anlpar: u16, gbcr: u16, gbsr: u16): bool
contract decode_full_duplex
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 0
	stack_net 0
end

region text, align=16

decode_link_mbps:
	do
		let bmsr @ abi.arg0, anar @ abi.arg1, anlpar @ abi.arg2, gbcr @ abi.arg3, gbsr @ abi.arg4
		let out @ abi.ret0, common @ abi.t0, tmp @ abi.t1

		bmsr &= 0xffff
		anar &= 0xffff
		anlpar &= 0xffff
		gbcr &= 0xffff
		gbsr &= 0xffff

		tmp = bmsr
		tmp &= BMSR_LSTATUS
		if tmp == 0 then
			out = 0
			ret
		end

		// 1000BASE-T full or half duplex
		tmp = gbcr
		tmp &= GBCR_1000FULL
		if tmp ~= 0 then
			tmp = gbsr
			tmp &= GBSR_LP_1000FULL
			if tmp ~= 0 then
				movi @out, 1000
				ret
			end
		end

		tmp = gbcr
		tmp &= GBCR_1000HALF
		if tmp ~= 0 then
			tmp = gbsr
			tmp &= GBSR_LP_1000HALF
			if tmp ~= 0 then
				movi @out, 1000
				ret
			end
		end

		// Clause 22 common technology ability (100BASE-TX/T4, then 10BASE-T)
		common = anar
		common &= anlpar

		tmp = common
		tmp &= ADVERTISE_100FULL | ADVERTISE_100HALF | ADVERTISE_100BASE4
		if tmp ~= 0 then
			out = 100
			ret
		end

		tmp = common
		tmp &= ADVERTISE_10FULL | ADVERTISE_10HALF
		if tmp ~= 0 then
			out = 10
			ret
		end

		out = 0
		ret
	end

decode_mmd_mbps:
	do
		let adv @ abi.arg0, lp @ abi.arg1
		let out @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1

		adv &= 0xffff
		lp &= 0xffff

		// 10GBASE-T (highest priority)
		t0 = adv
		t0 &= MMD_ADV_10000
		if t0 ~= 0 then
			t1 = lp
			t1 &= MMD_LP_10000
			if t1 ~= 0 then
				movi @out, 10000
				ret
			end
		end

		// 5GBASE-T
		t0 = adv
		t0 &= MMD_ADV_5000
		if t0 ~= 0 then
			t1 = lp
			t1 &= MMD_LP_5000
			if t1 ~= 0 then
				movi @out, 5000
				ret
			end
		end

		// 2.5GBASE-T
		t0 = adv
		t0 &= MMD_ADV_2500
		if t0 ~= 0 then
			t1 = lp
			t1 &= MMD_LP_2500
			if t1 ~= 0 then
				movi @out, 2500
				ret
			end
		end

		out = 0
		ret
	end

decode_full_duplex:
	do
		let anar @ abi.arg0, anlpar @ abi.arg1, gbcr @ abi.arg2, gbsr @ abi.arg3
		let out @ abi.ret0, common @ abi.t0, tmp @ abi.t1

		anar &= 0xffff
		anlpar &= 0xffff
		gbcr &= 0xffff
		gbsr &= 0xffff

		// IEEE 802.3 Annex 28B.3 priority: 1000FD > 1000HD > 100FD > 100T4 > 100HD > 10FD > 10HD
		tmp = gbcr
		tmp &= GBCR_1000FULL
		if tmp ~= 0 then
			tmp = gbsr
			tmp &= GBSR_LP_1000FULL
			if tmp ~= 0 then
				out = 1
				ret
			end
		end

		tmp = gbcr
		tmp &= GBCR_1000HALF
		if tmp ~= 0 then
			tmp = gbsr
			tmp &= GBSR_LP_1000HALF
			if tmp ~= 0 then
				out = 0
				ret
			end
		end

		common = anar
		common &= anlpar

		tmp = common
		tmp &= ADVERTISE_100FULL
		if tmp ~= 0 then
			out = 1
			ret
		end

		movi @tmp, ADVERTISE_100BASE4 | ADVERTISE_100HALF
		tmp &= common
		if tmp ~= 0 then
			out = 0
			ret
		end

		tmp = common
		tmp &= ADVERTISE_10FULL
		if tmp ~= 0 then
			out = 1
			ret
		end

		out = 0
		ret
	end

end
