// std/usb/hub.asm — Layer 1: USB 2.0/3.2 Hub Class Descriptors, Setup Builders & xHCI Route Strings
// Dependencies: std/usb/desc.asm (zero OS/syscall references, 0 bytes on import, --no-simd, pin-safe)
// Regions: text

module_version 1, 0, 0

import "std/usb/desc.asm" as desc

// Hub Class Descriptor Types (USB 2.0 §11.23.2.1 / USB 3.2 §10.15.2.1)
DT_HUB = 0x29 // advise:ignore enum-opportunity
DT_SS_HUB = 0x2A

// Hub Class Request Types (USB 2.0 §11.24.2)
RT_HUB_IN = 0xA0
RT_PORT_OUT = 0x23
RT_PORT_IN = 0xA3

// Hub Port Feature Selectors (USB 2.0 Table 11-17)
PORT_FEAT_RESET = 4
PORT_FEAT_POWER = 8
PORT_FEAT_C_CONNECTION = 16
PORT_FEAT_C_RESET = 20

// Hub Port Status Bits (USB 2.0 Table 11-21)
PORT_STAT_CONN = 1 << 0
PORT_STAT_ENABLE = 1 << 1
PORT_STAT_RESET = 1 << 4
PORT_STAT_POWER = 1 << 8
PORT_STAT_LOW_SPEED = 1 << 9
PORT_STAT_HIGH_SPEED = 1 << 10

// Hub Port Change Bits (USB 2.0 Table 11-22)
PORT_CHG_CONN = 1 << 0
PORT_CHG_RESET = 1 << 4

// Wire-Packed Hub Class Structures
struct HubDesc
	length: u8
	desc_type: u8
	num_ports: u8
	characteristics: u16
	pwr_on_to_pwr_good: u8
	hub_contr_current: u8
	device_removable: u8
	port_pwr_ctrl_mask: u8
end
assert HubDesc.SIZE == 9

struct HubPortStatus
	status: u16
	change: u16
end
assert HubPortStatus.SIZE == 4

// hydro: function setup_get_hub_desc(dst: *desc.SetupPacket, is_ss: bool, max_len: u16)
contract setup_get_hub_desc
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   none
	clobbers  abi.volatile_gp, flags
	stack_max 0
	stack_net 0
end

// hydro: function setup_get_port_status(dst: *desc.SetupPacket, port: u16)
contract setup_get_port_status
	inputs    abi.arg0, abi.arg1
	outputs   none
	clobbers  abi.volatile_gp, flags
	stack_max 0
	stack_net 0
end

// hydro: function setup_set_port_feature(dst: *desc.SetupPacket, port: u16, feature: u16)
contract setup_set_port_feature
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   none
	clobbers  abi.volatile_gp, flags
	stack_max 0
	stack_net 0
end

// hydro: function setup_clear_port_feature(dst: *desc.SetupPacket, port: u16, feature: u16)
contract setup_clear_port_feature
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   none
	clobbers  abi.volatile_gp, flags
	stack_max 0
	stack_net 0
end

// hydro: function route_string_append(parent_route: u32, depth: u8, port_num: u8): u32
contract route_string_append
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 0
	stack_net 0
end

region text, align=16

setup_get_hub_desc:
	do
		let dst @ abi.arg0, is_ss @ abi.arg1, max_len @ abi.arg2
		let tmp @ abi.t0
		if dst == 0 then
			ret
		end
		tmp = RT_HUB_IN
		mem8[dst + desc.SetupPacket.request_type] = tmp
		tmp = desc.REQ_GET_DESCRIPTOR
		mem8[dst + desc.SetupPacket.request] = tmp
		is_ss &= 0xFF
		if is_ss ~= 0 then
			tmp = DT_SS_HUB << 8
		else
			tmp = DT_HUB << 8
		end
		mem16[dst + desc.SetupPacket.value] = tmp
		tmp = 0
		mem16[dst + desc.SetupPacket.index] = tmp
		mem16[dst + desc.SetupPacket.length] = max_len
		ret
	end

setup_get_port_status:
	do
		let dst @ abi.arg0, port @ abi.arg1
		let tmp @ abi.t0
		if dst == 0 then
			ret
		end
		tmp = RT_PORT_IN
		mem8[dst + desc.SetupPacket.request_type] = tmp
		tmp = desc.REQ_GET_STATUS
		mem8[dst + desc.SetupPacket.request] = tmp
		tmp = 0
		mem16[dst + desc.SetupPacket.value] = tmp
		mem16[dst + desc.SetupPacket.index] = port
		tmp = HubPortStatus.SIZE
		mem16[dst + desc.SetupPacket.length] = tmp
		ret
	end

setup_set_port_feature:
	do
		let dst @ abi.arg0, port @ abi.arg1, feature @ abi.arg2
		let tmp @ abi.t0
		if dst == 0 then
			ret
		end
		tmp = RT_PORT_OUT
		mem8[dst + desc.SetupPacket.request_type] = tmp
		tmp = desc.REQ_SET_FEATURE
		mem8[dst + desc.SetupPacket.request] = tmp
		mem16[dst + desc.SetupPacket.value] = feature
		mem16[dst + desc.SetupPacket.index] = port
		tmp = 0
		mem16[dst + desc.SetupPacket.length] = tmp
		ret
	end

setup_clear_port_feature:
	do
		let dst @ abi.arg0, port @ abi.arg1, feature @ abi.arg2
		let tmp @ abi.t0
		if dst == 0 then
			ret
		end
		tmp = RT_PORT_OUT
		mem8[dst + desc.SetupPacket.request_type] = tmp
		tmp = desc.REQ_CLEAR_FEATURE
		mem8[dst + desc.SetupPacket.request] = tmp
		mem16[dst + desc.SetupPacket.value] = feature
		mem16[dst + desc.SetupPacket.index] = port
		tmp = 0
		mem16[dst + desc.SetupPacket.length] = tmp
		ret
	end

route_string_append:
	do
		let route @ abi.arg0, depth @ abi.arg1, port_num @ abi.arg2
		let mask @ abi.t0, tmp @ abi.t1
		let res @ abi.ret0
		movi @mask, 0xFFFFF
		route &= mask
		depth &= 0xFF
		port_num &= 0xFF
		if port_num == 0 then
			res := route
			ret
		end
		if port_num >u 15 then
			port_num = 15
		end
		match depth
			when 0 then
				movi @tmp, 0xFFFF0
				route &= tmp
				route |= port_num
			when 1 then
				movi @tmp, 0xFFF0F
				route &= tmp
				port_num <<= 4
				route |= port_num
			when 2 then
				movi @tmp, 0xFF0FF
				route &= tmp
				port_num <<= 8
				route |= port_num
			when 3 then
				movi @tmp, 0xF0FFF
				route &= tmp
				port_num <<= 12
				route |= port_num
			when 4 then
				movi @tmp, 0x0FFFF
				route &= tmp
				port_num <<= 16
				route |= port_num
			else
				// depth >= 5: xHCI supports at most 5 hub tiers
		end
		route &= mask
		res := route
		ret
	end

end
