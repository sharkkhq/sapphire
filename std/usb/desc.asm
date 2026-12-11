// std/usb/desc.asm — Layer 0/1: USB 2.0/3.2 Standard Descriptors & Chain Iterator
// Dependencies: none (zero OS/syscall references, 0 bytes on import, --no-simd, pin-safe)
// Regions: text

module_version 1, 0, 0

// Standard USB Device Request Codes (USB 2.0/3.2 Table 9-5)
REQ_GET_STATUS = 0
REQ_CLEAR_FEATURE = 1
REQ_SET_FEATURE = 3
REQ_SET_ADDRESS = 5 // advise:ignore enum-opportunity
REQ_GET_DESCRIPTOR = 6
REQ_SET_DESCRIPTOR = 7
REQ_GET_CONFIGURATION = 8
REQ_SET_CONFIGURATION = 9
REQ_GET_INTERFACE = 10
REQ_SET_INTERFACE = 11
REQ_SYNCH_FRAME = 12
REQ_SET_SEL = 48
REQ_SET_ISOCH_DELAY = 49

// Standard & Class Descriptor Type Codes
DESC_DEVICE = 1 // advise:ignore prefix-stutter, enum-opportunity
DESC_CONFIG = 2 // advise:ignore prefix-stutter
DESC_STRING = 3 // advise:ignore prefix-stutter
DESC_INTERFACE = 4 // advise:ignore prefix-stutter
DESC_ENDPOINT = 5 // advise:ignore prefix-stutter
DESC_BOS = 15 // advise:ignore prefix-stutter
DESC_DEV_CAP = 16 // advise:ignore prefix-stutter
DESC_HID = 0x21 // advise:ignore prefix-stutter
DESC_HID_REPORT = 0x22 // advise:ignore prefix-stutter
DESC_HUB = 0x29 // advise:ignore prefix-stutter
DESC_SS_HUB = 0x2A // advise:ignore prefix-stutter
DESC_SS_EP_COMP = 48 // advise:ignore prefix-stutter

// Wire-Packed Standard Descriptor Structs
struct SetupPacket
	request_type: u8
	request: u8
	value: u16
	index: u16
	length: u16
end
assert SetupPacket.SIZE == 8

struct DeviceDesc
	length: u8
	desc_type: u8
	bcd_usb: u16
	dev_class: u8
	dev_subclass: u8
	dev_protocol: u8
	max_pkt0: u8
	vendor_id: u16
	product_id: u16
	bcd_device: u16
	i_manufacturer: u8
	i_product: u8
	i_serial: u8
	num_configs: u8
end
assert DeviceDesc.SIZE == 18

struct ConfigDesc
	length: u8
	desc_type: u8
	total_length: u16
	num_interfaces: u8
	config_value: u8
	i_config: u8
	attributes: u8
	max_power: u8
end
assert ConfigDesc.SIZE == 9

struct InterfaceDesc
	length: u8
	desc_type: u8
	iface_num: u8
	alt_setting: u8
	num_endpoints: u8
	iface_class: u8
	iface_subclass: u8
	iface_protocol: u8
	i_iface: u8
end
assert InterfaceDesc.SIZE == 9

struct EndpointDesc
	length: u8
	desc_type: u8
	ep_addr: u8
	attributes: u8
	max_pkt_size: u16
	interval: u8
end
assert EndpointDesc.SIZE == 7

struct SsEpCompDesc
	length: u8
	desc_type: u8
	max_burst: u8
	attributes: u8
	bytes_per_interval: u16
end
assert SsEpCompDesc.SIZE == 6

struct BosDesc
	length: u8
	desc_type: u8
	total_length: u16
	num_dev_caps: u8
end
assert BosDesc.SIZE == 5

struct HidDesc
	length: u8
	desc_type: u8
	bcd_hid: u16
	country_code: u8
	num_descriptors: u8
	report_desc_type: u8
	report_desc_len: u16
end
assert HidDesc.SIZE == 9

struct DescIter, layout=c
	base: ptr
	len: usize
	offset: usize
end
assert DescIter.SIZE == 24

// hydro: function iter_init(it: *DescIter, buf: *const u8, len: usize): bool
contract iter_init
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 0
	stack_net 0
end

// hydro: function iter_next(it: *DescIter, out_type: *u8, out_ptr: *ptr, out_len: *u8): i64
contract iter_next
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 0
	stack_net 0
end

// hydro: function find_next(it: *DescIter, want_type: u8, out_ptr: *ptr, out_len: *u8): bool
contract find_next
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 32
	stack_net 0
end

region text, align=16

iter_init:
	do
		let it @ abi.arg0, buf @ abi.arg1, len @ abi.arg2
		let zero @ abi.arg3
		let res @ abi.ret0
		if it == 0 then
			res = 0
			ret
		end
		if len ~= 0 then
			if buf == 0 then
				res = 0
				ret
			end
		end
		zero = 0
		mem64[it + DescIter.base] = buf
		mem64[it + DescIter.len] = len
		mem64[it + DescIter.offset] = zero
		res = 1
		ret
	end

iter_next:
	do
		let it @ abi.arg0, out_type @ abi.arg1, out_ptr @ abi.arg2, out_len @ abi.arg3
		let base @ abi.arg4, total_len @ abi.arg5
		let cur_off @ abi.t0, rem @ abi.t1
		let res @ abi.ret0
		if it == 0 then
			res = -1
			ret
		end
		base = mem64[it + DescIter.base]
		total_len = mem64[it + DescIter.len]
		cur_off = mem64[it + DescIter.offset]
		if cur_off == total_len then
			res = 0
			ret
		end
		if cur_off >u total_len then
			res = -1
			ret
		end
		if base == 0 then
			res = -1
			ret
		end
		rem = total_len
		rem -= cur_off
		if rem <u 2 then
			res = -1
			ret
		end
		base += cur_off
		total_len = mem8[base + 0]
		if total_len <u 2 then
			res = -1
			ret
		end
		if total_len >u rem then
			res = -1
			ret
		end
		rem = mem8[base + 1]
		if out_type ~= 0 then
			mem8[out_type] = rem
		end
		if out_ptr ~= 0 then
			mem64[out_ptr] = base
		end
		if out_len ~= 0 then
			mem8[out_len] = total_len
		end
		cur_off += total_len
		mem64[it + DescIter.offset] = cur_off
		res = 1
		ret
	end

find_next:
	do
		let it @ abi.arg0, want_type @ abi.arg1, out_ptr @ abi.arg2, out_len @ abi.arg3
		let base @ abi.arg4, total_len @ abi.arg5
		let cur_off @ abi.t0, rem @ abi.t1
		let dlen @ abi.s0, dptr @ abi.s1
		let res @ abi.ret0
		if it == 0 then
			res = 0
			ret
		end
		want_type &= 0xFF
		base = mem64[it + DescIter.base]
		total_len = mem64[it + DescIter.len]
		cur_off = mem64[it + DescIter.offset]
		if base == 0 then
			res = 0
			ret
		end
		frame save abi.s0, abi.s1, align 16
			while cur_off <u total_len do
				rem = total_len
				rem -= cur_off
				if rem <u 2 then
					res = 0
					goto .done
				end
				dptr = base
				dptr += cur_off
				dlen = mem8[dptr + 0]
				if dlen <u 2 then
					res = 0
					goto .done
				end
				if dlen >u rem then
					res = 0
					goto .done
				end
				cur_off += dlen
				mem64[it + DescIter.offset] = cur_off
				rem = mem8[dptr + 1]
				if rem == want_type then
					if out_ptr ~= 0 then
						mem64[out_ptr] = dptr
					end
					if out_len ~= 0 then
						mem8[out_len] = dlen
					end
					res = 1
					goto .done
				end
			end
			res = 0
			.done:
		end
		ret
	end

end
