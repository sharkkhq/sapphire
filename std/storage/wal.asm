// std/storage/wal.asm — Layer 2: Portable 6-ABI Crash-Safe Write-Ahead Log (WAL)
// Dependencies: Layer 1 (std/hash/crc32c.asm), Layer 2 (std/os/fs.asm)
// Regions: text (0 bytes emitted on import)
// Zero hidden globals, zero heap — caller-owned Wal state struct & scratch buffers.

module_version 1, 0, 0

import "../os/fs.asm" as osfs
import "../hash/crc32c.hydro" as crc32c

// ---- Constants ----
MAGIC       = 0x314C4157        // "WAL1" little-endian
MAX_PAYLOAD = 0x01000000        // 16 MiB max payload per record

// Portable negative-errno return codes (identical to Linux/Darwin errno values)
_ERR_EINTR  = 4
_ERR_EIO    = 5
_ERR_EINVAL = 22
_ERR_ENOSPC = 28

// ---- On-Disk Little-Endian Record Header (16 bytes) ----
// CRC32C is computed over [flags(4) || payload_len(4) || payload(payload_len)].
struct WalRecHdr, layout=c
	magic:       u32            // +0  (MAGIC)
	flags:       u32            // +4
	payload_len: u32            // +8
	crc32c:      u32            // +12
end
assert WalRecHdr.magic == 0
assert WalRecHdr.flags == 4
assert WalRecHdr.payload_len == 8
assert WalRecHdr.crc32c == 12
assert WalRecHdr.SIZE == 16

// ---- Caller-Owned WAL Handle (32 bytes) ----
struct Wal, layout=c
	fd:             i64         // +0
	write_off:      u64         // +8
	valid_records:  u64         // +16
	truncated_tail: u64         // +24
end
assert Wal.fd == 0
assert Wal.write_off == 8
assert Wal.valid_records == 16
assert Wal.truncated_tail == 24
assert Wal.SIZE == 32

// ---- 6-ABI Record Read Descriptor & Result (40 bytes) ----
struct WalReadResult, layout=c
	hdr:      WalRecHdr         // +0  (16B: magic, flags, payload_len, crc32c)
	dst:      u64               // +16 (caller output buffer *u8)
	dst_cap:  u64               // +24 (caller output buffer capacity)
	next_off: u64               // +32 (filled on success: offset + 16 + payload_len)
end
assert WalReadResult.hdr == 0
assert WalReadResult.dst == 16
assert WalReadResult.dst_cap == 24
assert WalReadResult.next_off == 32
assert WalReadResult.SIZE == 40

// ============================================================================
// Internal Helper Contracts
// ============================================================================

if_abi win64
	contract pread_all
		inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
		outputs   abi.ret0
		clobbers  abi.volatile, flags
		stack_max 608
		stack_net 0
	end

	contract pwrite_all
		inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
		outputs   abi.ret0
		clobbers  abi.volatile, flags
		stack_max 608
		stack_net 0
	end
else
	contract pread_all
		inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
		outputs   abi.ret0
		clobbers  abi.volatile_gp, abi.lr, flags
		stack_max 416
		stack_net 0
	end

	contract pwrite_all
		inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
		outputs   abi.ret0
		clobbers  abi.volatile_gp, abi.lr, flags
		stack_max 416
		stack_net 0
	end
end

// ============================================================================
// Public Routine Contracts
// ============================================================================

if_abi win64
	// hydro: function open(w: *Wal, path: *const u8): isize
	contract open
		inputs    abi.arg0, abi.arg1
		outputs   abi.ret0
		clobbers  abi.volatile, flags
		stack_max 192
		stack_net 0
	end

	// hydro: function append(w: *Wal, flags: u32, payload: *const u8, len: usize): isize
	contract append
		inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
		outputs   abi.ret0
		clobbers  abi.volatile, flags
		stack_max 768
		stack_net 0
	end

	// hydro: function sync(w: *Wal): i32
	contract sync
		inputs    abi.arg0
		outputs   abi.ret0
		clobbers  abi.volatile, flags
		stack_max 112
		stack_net 0
	end

	// hydro: function read_into(w: *Wal, off: u64, res: *WalReadResult): isize
	contract read_into
		inputs    abi.arg0, abi.arg1, abi.arg2
		outputs   abi.ret0
		clobbers  abi.volatile, flags
		stack_max 768
		stack_net 0
	end

	// hydro: function read_record(w: *Wal, off: u64, out_buf: *u8, out_cap: usize): (isize, u64)
	contract read_record
		inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
		outputs   abi.ret0, abi.ret1
		clobbers  abi.volatile, flags
		stack_max 896
		stack_net 0
	end

	// hydro: function read_at(w: *Wal, off: u64, hdr_out: *WalRecHdr, dst: *u8, dst_cap: usize): isize
	if_abi win64_x64
		contract read_at
			inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
			outputs   abi.ret0
			clobbers  abi.volatile, flags
			stack_max 912
			stack_net 0
		end
	else
		contract read_at
			inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4
			outputs   abi.ret0
			clobbers  abi.volatile, flags
			stack_max 912
			stack_net 0
		end
	end

	// hydro: function recover(w: *Wal, scratch: *u8, scratch_cap: usize): isize
	contract recover
		inputs    abi.arg0, abi.arg1, abi.arg2
		outputs   abi.ret0
		clobbers  abi.volatile, flags
		stack_max 768
		stack_net 0
	end

	// hydro: function close(w: *Wal): i32
	contract close
		inputs    abi.arg0
		outputs   abi.ret0
		clobbers  abi.volatile, flags
		stack_max 112
		stack_net 0
	end
else
	// hydro: function open(w: *Wal, path: *const u8): isize
	contract open
		inputs    abi.arg0, abi.arg1
		outputs   abi.ret0
		clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.ret1, abi.t0, abi.syscall_clobbers, flags
		stack_max 208
		stack_net 0
	end

	// hydro: function append(w: *Wal, flags: u32, payload: *const u8, len: usize): isize
	contract append
		inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
		outputs   abi.ret0
		clobbers  abi.volatile_gp, abi.syscall_clobbers, flags
		stack_max 480
		stack_net 0
	end

	// hydro: function sync(w: *Wal): i32
	contract sync
		inputs    abi.arg0
		outputs   abi.ret0
		clobbers  abi.arg0, abi.arg1, abi.ret1, abi.syscall_clobbers, flags
		stack_max 0
		stack_net 0
	end

	// hydro: function read_into(w: *Wal, off: u64, res: *WalReadResult): isize
	contract read_into
		inputs    abi.arg0, abi.arg1, abi.arg2
		outputs   abi.ret0
		clobbers  abi.volatile_gp, abi.syscall_clobbers, flags
		stack_max 480
		stack_net 0
	end

	// hydro: function read_record(w: *Wal, off: u64, out_buf: *u8, out_cap: usize): (isize, u64)
	contract read_record
		inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
		outputs   abi.ret0, abi.ret1
		clobbers  abi.volatile_gp, abi.syscall_clobbers, flags
		stack_max 560
		stack_net 0
	end

	// hydro: function read_at(w: *Wal, off: u64, hdr_out: *WalRecHdr, dst: *u8, dst_cap: usize): isize
	contract read_at
		inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4
		outputs   abi.ret0
		clobbers  abi.volatile_gp, abi.syscall_clobbers, flags
		stack_max 576
		stack_net 0
	end

	// hydro: function recover(w: *Wal, scratch: *u8, scratch_cap: usize): isize
	contract recover
		inputs    abi.arg0, abi.arg1, abi.arg2
		outputs   abi.ret0
		clobbers  abi.volatile_gp, abi.syscall_clobbers, flags
		stack_max 560
		stack_net 0
	end

	// hydro: function close(w: *Wal): i32
	contract close
		inputs    abi.arg0
		outputs   abi.ret0
		clobbers  abi.arg0, abi.ret1, abi.t0, abi.t1, abi.syscall_clobbers, flags
		stack_max 0
		stack_net 0
	end
end

// ============================================================================
// Code Region
// ============================================================================
region text, align=16

// Legacy WAL adapter: short reads report their actual length for tail recovery.
pread_all:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, result @ abi.ret0, value @ abi.t0
		frame save abi.lr, locals(span: osfs.Span, count: u64), outargs 32, align 16
			mem64[stack + frame.span + osfs.Span.data] = a1
			mem64[stack + frame.span + osfs.Span.len] = a2
			a2 := a3
			addr_stack @a1, frame.span
			addr_stack @a3, frame.count
			invoke osfs.read_exact_at
			value = osfs.ERR_EOF
			if result == value then
				result = mem64[stack + frame.count]
			elseif result == 0 then
				result = mem64[stack + frame.count]
			else
				value = osfs.ERR_OS
				if result <=s value then
					result -= value
				end
			end
		end
		ret
	end

pwrite_all:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, result @ abi.ret0, value @ abi.t0
		frame save abi.lr, locals(span: osfs.Span, count: u64), outargs 32, align 16
			mem64[stack + frame.span + osfs.Span.data] = a1
			mem64[stack + frame.span + osfs.Span.len] = a2
			a2 := a3
			addr_stack @a1, frame.span
			addr_stack @a3, frame.count
			invoke osfs.write_all_at
			value = osfs.ERR_ZERO
			if result == value then
				result = -5
			elseif result == 0 then
				result = mem64[stack + frame.count]
			else
				value = osfs.ERR_OS
				if result <=s value then
					result -= value
				end
			end
		end
		ret
	end

// open(w: *Wal, path: *const u8) -> 0 or -errno
open:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1
		let t0 @ abi.t0, res @ abi.ret0
		let w @ abi.s0, fd @ abi.s1

		frame save abi.lr, abi.s0, abi.s1, locals(err: u64), align 16
			if a0 == 0 then
				res = -_ERR_EINVAL
				goto .wo_done
			end
			if a1 == 0 then
				res = -_ERR_EINVAL
				goto .wo_done
			end
			w = a0

			// Open or create read/write handle
			a0 = a1
			invoke osfs.open_rw_create
			if res <s 0 then
				goto .wo_done
			end
			fd = res

			// Discover current file size
			a0 = fd
			invoke osfs.handle_size
			if res <s 0 then
				mem64[stack + frame.err] = res
				a0 = fd
				invoke osfs.close
				res = mem64[stack + frame.err]
				goto .wo_done
			end

			mem64[w + Wal.fd] = fd
			mem64[w + Wal.write_off] = res
			t0 = 0
			mem64[w + Wal.valid_records] = t0
			mem64[w + Wal.truncated_tail] = t0
			res = 0
			.wo_done:
		end
		ret
	end

// append(w: *Wal, flags: u32, payload: *const u8, len: usize) -> record offset (>= 0) or -errno
append:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let t0 @ abi.t0, res @ abi.ret0
		let w @ abi.s0, payload @ abi.s1, plen @ abi.s2, off @ abi.s3, fd @ abi.s4

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(hdr: u8[16]), align 16
			if a0 == 0 then
				res = -_ERR_EINVAL
				goto .wa_done
			end
			movi @t0, MAX_PAYLOAD
			if a3 >u t0 then
				res = -_ERR_EINVAL
				goto .wa_done
			end
			if a3 ~= 0 then
				if a2 == 0 then
					res = -_ERR_EINVAL
					goto .wa_done
				end
			end

			w = a0
			payload = a2
			plen = a3
			fd = mem64[w + Wal.fd]
			off = mem64[w + Wal.write_off]

			// Build 16B header on stack
			movi @t0, MAGIC
			mem32[stack + frame.hdr + WalRecHdr.magic] = t0:32
			mem32[stack + frame.hdr + WalRecHdr.flags] = a1:32
			mem32[stack + frame.hdr + WalRecHdr.payload_len] = plen:32

			// CRC32C over [flags(4) || payload_len(4) || payload(plen)]
			a0 = 0
			addr_stack @a1, frame.hdr + WalRecHdr.flags
			a2 = 8
			invoke crc32c.update
			if plen ~= 0 then
				a0 := res
				a1 = payload
				a2 = plen
				invoke crc32c.update
			end
			mem32[stack + frame.hdr + WalRecHdr.crc32c] = res:32

			// Write 16B header at off
			a0 = fd
			addr_stack @a1, frame.hdr
			a2 = WalRecHdr.SIZE
			a3 = off
			invoke pwrite_all
			if res <s 0 then
				goto .wa_done
			end

			// Write payload at off + 16
			if plen ~= 0 then
				a0 = fd
				a1 = payload
				a2 = plen
				a3 = off
				a3 += WalRecHdr.SIZE
				invoke pwrite_all
				if res <s 0 then
					goto .wa_done
				end
			end

			// Advance write_off and valid_records
			t0 = off
			t0 += WalRecHdr.SIZE
			t0 += plen
			mem64[w + Wal.write_off] = t0
			t0 = mem64[w + Wal.valid_records]
			t0 += 1
			mem64[w + Wal.valid_records] = t0
			res = off
			.wa_done:
		end
		ret
	end

// sync(w: *Wal) -> 0 or -errno
if_abi win64
	sync:
		do
			let a0 @ abi.arg0, res @ abi.ret0
			frame save abi.lr, align 16
				if a0 == 0 then
					res = -_ERR_EINVAL
					goto .ws_done
				end
				a0 = mem64[a0 + Wal.fd]
				invoke osfs.fdatasync
				if res ~= 0 then
					res = 0
				else
					res = -_ERR_EIO
				end
				.ws_done:
			end
			ret
		end
else
	sync:
		do
			let a0 @ abi.arg0, res @ abi.ret0
			if a0 == 0 then
				res = -_ERR_EINVAL
				ret
			end
			a0 = mem64[a0 + Wal.fd]
			tail_invoke osfs.fdatasync
		end
end

// read_into(w: *Wal, off: u64, out: *WalReadResult) -> payload_len (>= 0) or -errno
read_into:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let t0 @ abi.t0, res @ abi.ret0
		let fd @ abi.s0, off @ abi.s1, out @ abi.s2, dst @ abi.s3, dst_cap @ abi.s4

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(hdr: u8[16]), align 16
			if a0 == 0 then
				res = -_ERR_EINVAL
				goto .wri_done
			end
			if a2 == 0 then
				res = -_ERR_EINVAL
				goto .wri_done
			end
			fd = mem64[a0 + Wal.fd]
			off = a1
			out = a2
			dst = mem64[out + WalReadResult.dst]
			dst_cap = mem64[out + WalReadResult.dst_cap]

			// Read 16B header at off
			a0 = fd
			addr_stack @a1, frame.hdr
			a2 = WalRecHdr.SIZE
			a3 = off
			invoke pread_all
			if res <s 0 then
				goto .wri_done
			end
			if res <u WalRecHdr.SIZE then
				res = -_ERR_EIO
				goto .wri_done
			end

			// Verify magic
			a0 = mem32[stack + frame.hdr + WalRecHdr.magic]
			movi @t0, MAGIC
			if a0:32 ~= t0:32 then
				res = -_ERR_EIO
				goto .wri_done
			end

			// Check payload_len against max and dst_cap
			a2 = mem32[stack + frame.hdr + WalRecHdr.payload_len]
			movi @t0, MAX_PAYLOAD
			if a2 >u t0 then
				res = -_ERR_EIO
				goto .wri_done
			end
			if a2 >u dst_cap then
				res = -_ERR_ENOSPC
				goto .wri_done
			end

			// Read payload if non-empty
			if a2 ~= 0 then
				if dst == 0 then
					res = -_ERR_EINVAL
					goto .wri_done
				end
				a0 = fd
				a1 = dst
				a3 = off
				a3 += WalRecHdr.SIZE
				invoke pread_all
				if res <s 0 then
					goto .wri_done
				end
				t0 = mem32[stack + frame.hdr + WalRecHdr.payload_len]
				if res <u t0 then
					res = -_ERR_EIO
					goto .wri_done
				end
			end

			// Verify CRC32C over [flags(4) || payload_len(4) || payload(plen)]
			a0 = 0
			addr_stack @a1, frame.hdr + WalRecHdr.flags
			a2 = 8
			invoke crc32c.update
			t0 = mem32[stack + frame.hdr + WalRecHdr.payload_len]
			if t0 ~= 0 then
				a0 := res
				a1 = dst
				a2 = t0
				invoke crc32c.update
			end
			t0 = mem32[stack + frame.hdr + WalRecHdr.crc32c]
			if res:32 ~= t0:32 then
				res = -_ERR_EIO
				goto .wri_done
			end

			// Populate out.hdr and out.next_off
			t0 = mem64[stack + frame.hdr]
			mem64[out + WalReadResult.hdr] = t0
			t0 = mem64[stack + frame.hdr + 8]
			mem64[out + WalReadResult.hdr + 8] = t0
			res = mem32[stack + frame.hdr + WalRecHdr.payload_len]
			t0 = off
			t0 += WalRecHdr.SIZE
			t0 += res
			mem64[out + WalReadResult.next_off] = t0
			.wri_done:
		end
		ret
	end

// read_record(w: *Wal, off: u64, out_buf: *u8, out_cap: usize) -> (payload_len or -errno, next_off or 0)
read_record:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let r0 @ abi.ret0, r1 @ abi.ret1
		let out_p @ abi.s0

		frame save abi.lr, abi.s0, locals(res: u8[40]), align 16
			addr_stack @out_p, frame.res
			mem64[out_p + WalReadResult.dst] = a2
			mem64[out_p + WalReadResult.dst_cap] = a3
			a2 = out_p
			invoke read_into
			if r0 >=s 0 then
				r1 = mem64[out_p + WalReadResult.next_off]
			else
				r1 = 0
			end
		end
		ret
	end

// read_at(w: *Wal, off: u64, hdr_out: *WalRecHdr, dst: *u8, dst_cap: usize) -> payload_len (>= 0) or -errno
read_at:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let t0 @ abi.t0, res @ abi.ret0
		let hdr_out @ abi.s0, out_p @ abi.s1

		if_abi win64_x64
			mov @t0, [rsp + 40]
		elseif_arch x86_64
			mov @t0, r8
		elseif_arch aarch64
			mov @t0, x4
		end

		frame save abi.lr, abi.s0, abi.s1, locals(rr: u8[40]), align 16
			hdr_out = a2
			addr_stack @out_p, frame.rr
			mem64[out_p + WalReadResult.dst] = a3
			mem64[out_p + WalReadResult.dst_cap] = t0
			a2 = out_p
			invoke read_into
			if res >=s 0 then
				if hdr_out ~= 0 then
					t0 = mem64[out_p + WalReadResult.hdr]
					mem64[hdr_out] = t0
					t0 = mem64[out_p + WalReadResult.hdr + 8]
					mem64[hdr_out + 8] = t0
				end
			end
		end
		ret
	end

// recover(w: *Wal, scratch: *u8, scratch_cap: usize) -> valid record count (>= 0) or -errno
recover:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let t0 @ abi.t0, res @ abi.ret0
		let w @ abi.s0, scratch @ abi.s1, scap @ abi.s2, off @ abi.s3, fsize @ abi.s4

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(hdr: u8[16], fd: u64, plen: u64, pay_off: u64, pay_rem: u64, crc: u64, chunk: u64, valid: u64), align 16
			if a0 == 0 then
				res = -_ERR_EINVAL
				goto .wrec_done
			end
			if a1 == 0 then
				res = -_ERR_EINVAL
				goto .wrec_done
			end
			if a2 == 0 then
				res = -_ERR_EINVAL
				goto .wrec_done
			end

			w = a0
			scratch = a1
			scap = a2
			t0 = mem64[w + Wal.fd]
			mem64[stack + frame.fd] = t0

			// Discover exact current file size
			a0 = t0
			invoke osfs.handle_size
			if res <s 0 then
				goto .wrec_done
			end
			fsize = res
			off = 0
			t0 = 0
			mem64[stack + frame.valid] = t0

			.wrec_loop:
			if off >=u fsize then
				goto .wrec_finish
			end
			// Must have at least 16 bytes for header
			t0 = fsize
			t0 -= off
			if t0 <u WalRecHdr.SIZE then
				goto .wrec_finish
			end

			// Read 16B header
			a0 = mem64[stack + frame.fd]
			addr_stack @a1, frame.hdr
			a2 = WalRecHdr.SIZE
			a3 = off
			invoke pread_all
			if res <s 0 then
				goto .wrec_done
			end
			if res <u WalRecHdr.SIZE then
				goto .wrec_finish
			end

			// Validate magic
			a0 = mem32[stack + frame.hdr + WalRecHdr.magic]
			movi @t0, MAGIC
			if a0:32 ~= t0:32 then
				goto .wrec_finish
			end

			// Validate payload_len bounds
			a0 = mem32[stack + frame.hdr + WalRecHdr.payload_len]
			movi @t0, MAX_PAYLOAD
			if a0 >u t0 then
				goto .wrec_finish
			end
			t0 = fsize
			t0 -= off
			t0 -= WalRecHdr.SIZE
			if a0 >u t0 then
				goto .wrec_finish
			end
			mem64[stack + frame.plen] = a0
			mem64[stack + frame.pay_rem] = a0
			t0 = off
			t0 += WalRecHdr.SIZE
			mem64[stack + frame.pay_off] = t0

			// Stream CRC32C over [flags(4) || payload_len(4) || payload] in chunks up to scap
			a0 = 0
			addr_stack @a1, frame.hdr + WalRecHdr.flags
			a2 = 8
			invoke crc32c.update
			mem64[stack + frame.crc] = res

			.wrec_pay_loop:
			t0 = mem64[stack + frame.pay_rem]
			if t0 == 0 then
				goto .wrec_pay_done
			end
			if t0 >u scap then
				t0 = scap
			end
			mem64[stack + frame.chunk] = t0

			a0 = mem64[stack + frame.fd]
			a1 = scratch
			a2 = t0
			a3 = mem64[stack + frame.pay_off]
			invoke pread_all
			if res <s 0 then
				goto .wrec_done
			end
			t0 = mem64[stack + frame.chunk]
			if res <u t0 then
				goto .wrec_finish
			end

			a0 = mem64[stack + frame.crc]
			a1 = scratch
			a2 = t0
			invoke crc32c.update
			mem64[stack + frame.crc] = res

			t0 = mem64[stack + frame.chunk]
			a0 = mem64[stack + frame.pay_off]
			a0 += t0
			mem64[stack + frame.pay_off] = a0
			a0 = mem64[stack + frame.pay_rem]
			a0 -= t0
			mem64[stack + frame.pay_rem] = a0
			goto .wrec_pay_loop

			.wrec_pay_done:

			// Compare CRC32C
			a0 = mem64[stack + frame.crc]
			t0 = mem32[stack + frame.hdr + WalRecHdr.crc32c]
			if a0:32 ~= t0:32 then
				goto .wrec_finish
			end

			// Valid record: advance off and valid count
			t0 = mem64[stack + frame.plen]
			off += WalRecHdr.SIZE
			off += t0
			t0 = mem64[stack + frame.valid]
			t0 += 1
			mem64[stack + frame.valid] = t0
			goto .wrec_loop

			.wrec_finish:
			mem64[w + Wal.write_off] = off
			t0 = mem64[stack + frame.valid]
			mem64[w + Wal.valid_records] = t0
			if off <u fsize then
				// Truncate corrupt/incomplete tail
				a0 = mem64[stack + frame.fd]
				a1 = off
				invoke osfs.ftruncate
				if res <s 0 then
					goto .wrec_done
				end
				t0 = 1
				mem64[w + Wal.truncated_tail] = t0
			else
				t0 = 0
				mem64[w + Wal.truncated_tail] = t0
			end
			res = mem64[stack + frame.valid]
			.wrec_done:
		end
		ret
	end

// close(w: *Wal) -> 0 or -errno
if_abi win64
	close:
		do
			let a0 @ abi.arg0, t0 @ abi.t0, t1 @ abi.t1, res @ abi.ret0
			assert_distinct a0, t0
			assert_distinct a0, t1
			frame save abi.lr, align 16
				if a0 == 0 then
					res = -_ERR_EINVAL
					goto .wc_done
				end
				t0 = mem64[a0 + Wal.fd]
				if t0 <s 0 then
					res = 0
					goto .wc_done
				end
				t1 = -1
				mem64[a0 + Wal.fd] = t1
				a0 = t0
				invoke osfs.close
				if res ~= 0 then
					res = 0
				else
					res = -_ERR_EIO
				end
				.wc_done:
			end
			ret
		end
else
	close:
		do
			let a0 @ abi.arg0, t0 @ abi.t0, t1 @ abi.t1, res @ abi.ret0
			assert_distinct a0, t0
			assert_distinct a0, t1
			if a0 == 0 then
				res = -_ERR_EINVAL
				ret
			end
			t0 = mem64[a0 + Wal.fd]
			if t0 <s 0 then
				res = 0
				ret
			end
			t1 = -1
			mem64[a0 + Wal.fd] = t1
			a0 = t0
			tail_invoke osfs.close
		end
end

end
