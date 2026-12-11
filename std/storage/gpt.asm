// std/storage/gpt.asm — Layer 1: Protective MBR & GUID Partition Table (GPT) Parser / Serializer
// Dependencies: std/hash/crc32.asm (genuinely freestanding, 0 bytes on import, pin-safe)
// Regions: text

module_version 1, 0, 0

import "std/hash/crc32.asm" as crc32

SECTOR_SIZE         = 512
MBR_SIG             = 0xaa55
MBR_SIG_OFFSET      = 510
MBR_PART_OFFSET     = 446
MBR_PART_COUNT      = 4
MBR_TYPE_PROTECTIVE = 0xee

SIGNATURE    = 0x5452415020494645
REVISION_1_0 = 0x00010000
HEADER_SIZE  = 92
ENTRY_SIZE   = 128
MIN_ENTRIES  = 128
MAX_HDR_SIZE = 512

struct MbrPartition
	boot_ind:  u8
	start_chs: u8[3]
	part_type: u8
	end_chs:   u8[3]
	lba_start: u32
	lba_count: u32
end
assert MbrPartition.SIZE == 16

struct Header
	signature:        u64
	revision:         u32
	header_size:      u32
	header_crc32:     u32
	reserved:         u32
	current_lba:      u64
	backup_lba:       u64
	first_usable_lba: u64
	last_usable_lba:  u64
	disk_guid:        u8[16]
	entries_lba:      u64
	num_entries:      u32
	entry_size:       u32
	entries_crc32:    u32
end
assert Header.SIZE == 92

struct Entry
	type_guid:  u8[16]
	part_guid:  u8[16]
	first_lba:  u64
	last_lba:   u64
	attributes: u64
	name_utf16: u16[36]
end
assert Entry.SIZE == 128

// hydro: function is_protective_mbr(mbr: *const u8, len: usize): bool
contract is_protective_mbr
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 0
	stack_net 0
end

// hydro: function build_protective_mbr(mbr: *u8, len: usize, total_sectors: u64): bool
contract build_protective_mbr
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 0
	stack_net 0
end

// hydro: function compute_header_crc32(hdr: *const u8, hdr_size: u32): u32
contract compute_header_crc32
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 64
	stack_net 0
end

// hydro: function validate_header(hdr: *const u8, hdr_len: usize, entries: *const u8, entries_len: usize): bool
contract validate_header
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 128
	stack_net 0
end

// hydro: function finalize_header(hdr: *u8, hdr_len: usize, entries: *const u8, entries_len: usize): bool
contract finalize_header
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 128
	stack_net 0
end

// hydro: function entry_is_used(entry: *const Entry): bool
contract entry_is_used
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 0
	stack_net 0
end

region text, align=16

is_protective_mbr:
	do
		let mbr @ abi.arg0, len @ abi.arg1
		let slot @ abi.arg2, ptr @ abi.t0, val @ abi.t1, out @ abi.ret0

		if mbr == 0 then
			out = 0
			ret
		end
		if len <u SECTOR_SIZE then
			out = 0
			ret
		end
		val = mem16[mbr + MBR_SIG_OFFSET]
		ptr = MBR_SIG
		if val ~= ptr then
			out = 0
			ret
		end
		ptr = mbr
		ptr += MBR_PART_OFFSET
		slot = 0
		while slot <u MBR_PART_COUNT do
			val = mem8[ptr + MbrPartition.part_type]
			if val == MBR_TYPE_PROTECTIVE then
				val = mem32[ptr + MbrPartition.lba_start]
				if val == 1 then
					out = 1
					ret
				end
			end
			ptr += MbrPartition.SIZE
			slot += 1
		end
		out = 0
		ret
	end

build_protective_mbr:
	do
		let mbr @ abi.arg0, len @ abi.arg1, total @ abi.arg2
		let idx @ abi.t0, ptr @ abi.t1, out @ abi.ret0

		if mbr == 0 then
			out = 0
			ret
		end
		if len <u SECTOR_SIZE then
			out = 0
			ret
		end
		idx = 0
		ptr = 0
		while idx <u SECTOR_SIZE do
			mem64[mbr + idx] = ptr
			idx += 8
		end

		ptr = mbr
		ptr += MBR_PART_OFFSET
		idx = 0x02
		mem8[ptr + MbrPartition.start_chs + 1] = idx
		idx = MBR_TYPE_PROTECTIVE
		mem8[ptr + MbrPartition.part_type] = idx
		idx = 0xff
		mem8[ptr + MbrPartition.end_chs] = idx
		mem8[ptr + MbrPartition.end_chs + 1] = idx
		mem8[ptr + MbrPartition.end_chs + 2] = idx
		idx = 1
		mem32[ptr + MbrPartition.lba_start] = idx

		if total >u 1 then
			movi @idx, 0xffffffff
			total -= 1
			if total <u idx then
				idx = total
			end
		else
			idx = 0
		end
		mem32[ptr + MbrPartition.lba_count] = idx
		idx = MBR_SIG
		mem16[mbr + MBR_SIG_OFFSET] = idx
		out = 1
		ret
	end

compute_header_crc32:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let tmp @ abi.t0, out @ abi.ret0

		frame save abi.lr, abi.s0, abi.s1, locals(zero4: u8[8]), align 16
			let p_hdr @ abi.s0, p_sz @ abi.s1

			a1:32 = a1:32
			if a0 == 0 then
				out = 0
				goto .done
			end
			if a1 <u HEADER_SIZE then
				out = 0
				goto .done
			end
			if a1 >u MAX_HDR_SIZE then
				out = 0
				goto .done
			end
			p_hdr = a0
			p_sz = a1
			tmp = 0
			mem64[stack + frame.zero4] = tmp

			// Hash bytes [0..16)
			a0 = 0
			a1 = p_hdr
			a2 = Header.header_crc32
			invoke crc32.update

			// Hash 4 zero bytes for [16..20)
			a0 := out
			addr_stack @a1, frame.zero4
			a2 = 4
			invoke crc32.update

			// Hash bytes [20..hdr_size)
			a0 := out
			a1 = p_hdr
			a1 += Header.reserved
			a2 = p_sz
			a2 -= Header.reserved
			invoke crc32.update
			.done:
		end
		ret
	end

validate_header:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let tmp @ abi.t0, tmp2 @ abi.t1, out @ abi.ret0

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, align 16
			let p_hdr @ abi.s0, p_ent @ abi.s1, p_ent_len @ abi.s2, p_hsz @ abi.s3

			if a0 == 0 then
				out = 0
				goto .done
			end
			if a1 <u HEADER_SIZE then
				out = 0
				goto .done
			end
			p_hdr = a0
			p_ent = a2
			p_ent_len = a3

			tmp = mem64[p_hdr + Header.signature]
			movi @tmp2, SIGNATURE
			if tmp ~= tmp2 then
				out = 0
				goto .done
			end
			p_hsz = mem32[p_hdr + Header.header_size]
			if p_hsz <u HEADER_SIZE then
				out = 0
				goto .done
			end
			if p_hsz >u MAX_HDR_SIZE then
				out = 0
				goto .done
			end
			if p_hsz >u a1 then
				out = 0
				goto .done
			end

			a0 = p_hdr
			a1 = p_hsz
			invoke compute_header_crc32
			tmp = mem32[p_hdr + Header.header_crc32]
			if out ~= tmp then
				out = 0
				goto .done
			end

			tmp = mem32[p_hdr + Header.entry_size]
			tmp2 = mem32[p_hdr + Header.num_entries]
			if tmp <u ENTRY_SIZE then
				out = 0
				goto .done
			end
			if tmp2 == 0 then
				out = 0
				goto .done
			end
			movi @a0, 4096
			if tmp >u a0 then
				out = 0
				goto .done
			end
			movi @a0, 16384
			if tmp2 >u a0 then
				out = 0
				goto .done
			end
			tmp *= tmp2

			if p_ent ~= 0 then
				if tmp >u p_ent_len then
					out = 0
					goto .done
				end
				a0 = p_ent
				a1 = tmp
				invoke crc32.hash
				tmp2 = mem32[p_hdr + Header.entries_crc32]
				if out ~= tmp2 then
					out = 0
					goto .done
				end
			end
			out = 1
			.done:
		end
		ret
	end

finalize_header:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let tmp @ abi.t0, tmp2 @ abi.t1, out @ abi.ret0

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, align 16
			let p_hdr @ abi.s0, p_ent @ abi.s1, p_ent_len @ abi.s2, p_hsz @ abi.s3

			if a0 == 0 then
				out = 0
				goto .done
			end
			if a1 <u HEADER_SIZE then
				out = 0
				goto .done
			end
			if a2 == 0 then
				out = 0
				goto .done
			end
			p_hdr = a0
			p_ent = a2
			p_ent_len = a3

			p_hsz = mem32[p_hdr + Header.header_size]
			if p_hsz <u HEADER_SIZE then
				out = 0
				goto .done
			end
			if p_hsz >u MAX_HDR_SIZE then
				out = 0
				goto .done
			end
			if p_hsz >u a1 then
				out = 0
				goto .done
			end
			tmp = mem32[p_hdr + Header.entry_size]
			tmp2 = mem32[p_hdr + Header.num_entries]
			if tmp <u ENTRY_SIZE then
				out = 0
				goto .done
			end
			if tmp2 == 0 then
				out = 0
				goto .done
			end
			movi @a0, 4096
			if tmp >u a0 then
				out = 0
				goto .done
			end
			movi @a0, 16384
			if tmp2 >u a0 then
				out = 0
				goto .done
			end
			tmp *= tmp2
			if tmp >u p_ent_len then
				out = 0
				goto .done
			end

			a0 = p_ent
			a1 = tmp
			invoke crc32.hash
			mem32[p_hdr + Header.entries_crc32] = out

			a0 = p_hdr
			a1 = p_hsz
			invoke compute_header_crc32
			mem32[p_hdr + Header.header_crc32] = out
			out = 1
			.done:
		end
		ret
	end

entry_is_used:
	do
		let ent @ abi.arg0, lo @ abi.t0, hi @ abi.t1, out @ abi.ret0
		if ent == 0 then
			out = 0
			ret
		end
		lo = mem64[ent + Entry.type_guid]
		hi = mem64[ent + Entry.type_guid + 8]
		lo |= hi
		if lo ~= 0 then
			out = 1
		else
			out = 0
		end
		ret
	end
end
