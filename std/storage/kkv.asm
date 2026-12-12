// std/storage/kkv.asm — Layer 2: Portable Cross-OS Crash-Safe Log-Structured KV Store
// Dependencies: std/storage/wal.asm, std/ds/hashmap.asm, std/compress/lz4.asm, std/os/fs.asm
// Regions: text (0 bytes emitted on import)
// Zero hidden globals, zero heap — caller-owned Kkv state, HashMap entries, and scratch buffers.

module_version 1, 0, 0

import "wal.asm" as wal
import "../ds/hashmap.asm" as hm
import "../compress/lz4.asm" as lz4
import "../os/fs.asm" as osfs

// ---- WAL Record Flags ----
REC_PUT_RAW = 1
REC_PUT_LZ4 = 2
REC_DELETE  = 3

// Portable negative-errno return codes (identical to Linux/Darwin errno values)
_ERR_EIO    = 5
_ERR_EINVAL = 22
_ERR_ENOSPC = 28

// ---- On-Disk KV Payload Subheader (16 bytes, followed by value bytes) ----
struct KkvRecSubHdr, layout=c
	key:              u64       // +0
	uncompressed_len: u32       // +8
	stored_len:       u32       // +12
end
assert KkvRecSubHdr.key == 0
assert KkvRecSubHdr.uncompressed_len == 8
assert KkvRecSubHdr.stored_len == 12
assert KkvRecSubHdr.SIZE == 16

// ---- 6-ABI Open Configuration Descriptor (32 bytes) ----
struct KkvOpenConfig, layout=c
	entries:     u64            // +0  (*hm.HmEntry)
	capacity:    u64            // +8  (power-of-two slot count)
	scratch:     u64            // +16 (*u8)
	scratch_cap: u64            // +24 (must be >= KkvRecSubHdr.SIZE)
end
assert KkvOpenConfig.entries == 0
assert KkvOpenConfig.capacity == 8
assert KkvOpenConfig.scratch == 16
assert KkvOpenConfig.scratch_cap == 24
assert KkvOpenConfig.SIZE == 32

// ---- Caller-Owned KKV Handle (96 bytes) ----
struct Kkv, layout=c
	wal:         wal.Wal        // +0  (32B)
	index:       hm.HashMap     // +32 (32B)
	scratch:     u64            // +64
	scratch_cap: u64            // +72
	lz4_scratch: u64            // +80 (optional 4 KiB *u32 pointer, 0 = raw-only)
	live_count:  u64            // +88
end
assert Kkv.wal == 0
assert Kkv.index == 32
assert Kkv.scratch == 64
assert Kkv.scratch_cap == 72
assert Kkv.lz4_scratch == 80
assert Kkv.live_count == 88
assert Kkv.SIZE == 96

// ============================================================================
// Internal Helper Contracts
// ============================================================================

if_abi win64
	contract _rename_file
		inputs    abi.arg0, abi.arg1
		outputs   abi.ret0
		clobbers  abi.volatile, flags
		stack_max 112
		stack_net 0
	end
else
	contract _rename_file
		inputs    abi.arg0, abi.arg1
		outputs   abi.ret0
		clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.ret1, abi.t0, abi.syscall_clobbers, flags
		stack_max 0
		stack_net 0
	end
end

// ============================================================================
// Public Routine Contracts
// ============================================================================

if_abi win64
	// hydro: function open_cfg(db: *Kkv, path: *const u8, cfg: *const KkvOpenConfig): isize
	contract open_cfg
		inputs    abi.arg0, abi.arg1, abi.arg2
		outputs   abi.ret0
		clobbers  abi.volatile, flags
		stack_max 608
		stack_net 0
	end

	// hydro: function open(db: *Kkv, path: *const u8, entries: *HmEntry, cap_pow2: usize, scratch: *u8, scratch_cap: usize): isize
	if_abi win64_x64
		contract open
			inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
			outputs   abi.ret0
			clobbers  abi.volatile, flags
			stack_max 704
			stack_net 0
		end
	else
		contract open
			inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5
			outputs   abi.ret0
			clobbers  abi.volatile, flags
			stack_max 704
			stack_net 0
		end
	end

	// hydro: function set_lz4_scratch(db: *Kkv, lz4_scratch_4k: *u32)
	contract set_lz4_scratch
		inputs    abi.arg0, abi.arg1
		outputs   none
		clobbers  flags
		stack_max 0
		stack_net 0
	end

	// hydro: function put(db: *Kkv, key: u64, val: *const u8, val_len: usize): isize
	contract put
		inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
		outputs   abi.ret0
		clobbers  abi.volatile, flags
		stack_max 528
		stack_net 0
	end

	// hydro: function get(db: *Kkv, key: u64, dst: *u8, dst_cap: usize): (usize, bool)
	contract get
		inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
		outputs   abi.ret0, abi.ret1
		clobbers  abi.volatile, flags
		stack_max 528
		stack_net 0
	end

	// hydro: function remove(db: *Kkv, key: u64): isize
	contract remove
		inputs    abi.arg0, abi.arg1
		outputs   abi.ret0
		clobbers  abi.volatile, flags
		stack_max 448
		stack_net 0
	end

	// hydro: function sync(db: *Kkv): i32
	contract sync
		inputs    abi.arg0
		outputs   abi.ret0
		clobbers  abi.volatile, flags
		stack_max 112
		stack_net 0
	end

	// hydro: function compact(db: *Kkv, tmp_path: *const u8, db_path: *const u8): isize
	contract compact
		inputs    abi.arg0, abi.arg1, abi.arg2
		outputs   abi.ret0
		clobbers  abi.volatile, flags
		stack_max 832
		stack_net 0
	end

	// hydro: function close(db: *Kkv): i32
	contract close
		inputs    abi.arg0
		outputs   abi.ret0
		clobbers  abi.volatile, flags
		stack_max 112
		stack_net 0
	end
else
	// hydro: function open_cfg(db: *Kkv, path: *const u8, cfg: *const KkvOpenConfig): isize
	contract open_cfg
		inputs    abi.arg0, abi.arg1, abi.arg2
		outputs   abi.ret0
		clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.ret0, abi.ret1, abi.t0, abi.t1, abi.syscall_clobbers, flags
		stack_max 448
		stack_net 0
	end

	// hydro: function open(db: *Kkv, path: *const u8, entries: *HmEntry, cap_pow2: usize, scratch: *u8, scratch_cap: usize): isize
	contract open
		inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5
		outputs   abi.ret0
		clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.ret0, abi.ret1, abi.t0, abi.t1, abi.syscall_clobbers, flags
		stack_max 544
		stack_net 0
	end

	// hydro: function set_lz4_scratch(db: *Kkv, lz4_scratch_4k: *u32)
	contract set_lz4_scratch
		inputs    abi.arg0, abi.arg1
		outputs   none
		clobbers  flags
		stack_max 0
		stack_net 0
	end

	// hydro: function put(db: *Kkv, key: u64, val: *const u8, val_len: usize): isize
	contract put
		inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
		outputs   abi.ret0
		clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.ret0, abi.ret1, abi.t0, abi.t1, abi.syscall_clobbers, flags
		stack_max 320
		stack_net 0
	end

	// hydro: function get(db: *Kkv, key: u64, dst: *u8, dst_cap: usize): (usize, bool)
	contract get
		inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
		outputs   abi.ret0, abi.ret1
		clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.ret0, abi.ret1, abi.t0, abi.t1, abi.syscall_clobbers, flags
		stack_max 320
		stack_net 0
	end

	// hydro: function remove(db: *Kkv, key: u64): isize
	contract remove
		inputs    abi.arg0, abi.arg1
		outputs   abi.ret0
		clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.ret0, abi.ret1, abi.t0, abi.t1, abi.syscall_clobbers, flags
		stack_max 224
		stack_net 0
	end

	// hydro: function sync(db: *Kkv): i32
	contract sync
		inputs    abi.arg0
		outputs   abi.ret0
		clobbers  abi.arg0, abi.arg1, abi.ret1, abi.syscall_clobbers, flags
		stack_max 0
		stack_net 0
	end

	// hydro: function compact(db: *Kkv, tmp_path: *const u8, db_path: *const u8): isize
	contract compact
		inputs    abi.arg0, abi.arg1, abi.arg2
		outputs   abi.ret0
		clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.ret0, abi.ret1, abi.t0, abi.t1, abi.syscall_clobbers, flags
		stack_max 672
		stack_net 0
	end

	// hydro: function close(db: *Kkv): i32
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

// Internal: _rename_file(old_path, new_path) -> 0 on success, < 0 on error
if_abi win64
	_rename_file:
		do
			let res @ abi.ret0
			frame save abi.lr, align 16
				invoke osfs.rename
				if res ~= 0 then
					res = 0
				else
					res = -_ERR_EIO
				end
			end
			ret
		end
else
	_rename_file:
		do
			tail_invoke osfs.rename
		end
end

// open_cfg(db: *Kkv, path: *const u8, cfg: *const KkvOpenConfig) -> recovered record count or -errno
open_cfg:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let t0 @ abi.t0, r0 @ abi.ret0, r1 @ abi.ret1
		let db @ abi.s0, path @ abi.s1, entries @ abi.s2, cap @ abi.s3, scratch @ abi.s4

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(hdr: u8[16], sub: u8[16], valid_recs: u64, off: u64, end_off: u64, err: u64), align 16
			if a0 == 0 then
				r0 = -_ERR_EINVAL
				goto .ko_done
			end
			if a1 == 0 then
				r0 = -_ERR_EINVAL
				goto .ko_done
			end
			if a2 == 0 then
				r0 = -_ERR_EINVAL
				goto .ko_done
			end

			entries = mem64[a2 + KkvOpenConfig.entries]
			cap = mem64[a2 + KkvOpenConfig.capacity]
			scratch = mem64[a2 + KkvOpenConfig.scratch]
			t0 = mem64[a2 + KkvOpenConfig.scratch_cap]

			if entries == 0 then
				r0 = -_ERR_EINVAL
				goto .ko_done
			end
			if scratch == 0 then
				r0 = -_ERR_EINVAL
				goto .ko_done
			end
			if t0 <u KkvRecSubHdr.SIZE then
				r0 = -_ERR_EINVAL
				goto .ko_done
			end

			db = a0
			path = a1

			mem64[db + Kkv.scratch] = scratch
			mem64[db + Kkv.scratch_cap] = t0
			t0 = 0
			mem64[db + Kkv.lz4_scratch] = t0
			mem64[db + Kkv.live_count] = t0

			// Initialize HashMap index
			a0 = db
			a0 += Kkv.index
			a1 = entries
			a2 = cap
			invoke hm.init // advise:ignore alias-clobber
			if r0 == 0 then
				r0 = -_ERR_EINVAL
				goto .ko_done
			end

			// Open WAL
			a0 = db
			a1 = path
			invoke wal.open // advise:ignore alias-clobber
			if r0 <s 0 then
				goto .ko_done
			end

			// Recover WAL (validates CRC32C and truncates any torn/corrupt tail)
			a0 = db
			a1 = scratch
			a2 = mem64[db + Kkv.scratch_cap]
			invoke wal.recover // advise:ignore alias-clobber
			if r0 <s 0 then
				mem64[stack + frame.err] = r0
				a0 = db
				invoke wal.close
				r0 = mem64[stack + frame.err]
				goto .ko_done
			end
			mem64[stack + frame.valid_recs] = r0

			// Replay all valid records from offset 0 .. db.wal.write_off
			t0 = 0
			mem64[stack + frame.off] = t0
			t0 = mem64[db + Kkv.wal + wal.Wal.write_off]
			mem64[stack + frame.end_off] = t0

			.ko_replay:
			a3 = mem64[stack + frame.off]
			t0 = mem64[stack + frame.end_off]
			if a3 >=u t0 then
				goto .ko_replayed
			end

			// Read 16B WAL header
			a0 = mem64[db + Kkv.wal + wal.Wal.fd]
			addr_stack @a1, frame.hdr
			a2 = wal.WalRecHdr.SIZE
			// a3 is already off
			invoke wal.pread_all // advise:ignore alias-clobber
			if r0 <s 0 then
				mem64[stack + frame.err] = r0
				goto .ko_fail_close
			end
			if r0 <u wal.WalRecHdr.SIZE then
				t0 = -_ERR_EIO
				mem64[stack + frame.err] = t0
				goto .ko_fail_close
			end

			// Check payload_len >= KkvRecSubHdr.SIZE
			t0 = mem32[stack + frame.hdr + wal.WalRecHdr.payload_len]
			if t0 >=u KkvRecSubHdr.SIZE then
				// Read 16B KV subheader at off + 16
				a0 = mem64[db + Kkv.wal + wal.Wal.fd]
				addr_stack @a1, frame.sub
				a2 = KkvRecSubHdr.SIZE
				a3 = mem64[stack + frame.off]
				a3 += wal.WalRecHdr.SIZE
				invoke wal.pread_all // advise:ignore alias-clobber
				if r0 <s 0 then
					mem64[stack + frame.err] = r0
					goto .ko_fail_close
				end
				if r0 <u KkvRecSubHdr.SIZE then
					t0 = -_ERR_EIO
					mem64[stack + frame.err] = t0
					goto .ko_fail_close
				end

				t0 = mem32[stack + frame.hdr + wal.WalRecHdr.flags]
				if t0 == REC_PUT_RAW then
					a0 = db
					a0 += Kkv.index
					a1 = mem64[stack + frame.sub + KkvRecSubHdr.key]
					a2 = mem64[stack + frame.off]
					invoke hm.put // advise:ignore alias-clobber
					if r1 == 0 then
						t0 = -_ERR_ENOSPC
						mem64[stack + frame.err] = t0
						goto .ko_fail_close
					end
				elseif t0 == REC_PUT_LZ4 then
					a0 = db
					a0 += Kkv.index
					a1 = mem64[stack + frame.sub + KkvRecSubHdr.key]
					a2 = mem64[stack + frame.off]
					invoke hm.put // advise:ignore alias-clobber
					if r1 == 0 then
						t0 = -_ERR_ENOSPC
						mem64[stack + frame.err] = t0
						goto .ko_fail_close
					end
				elseif t0 == REC_DELETE then
					a0 = db
					a0 += Kkv.index
					a1 = mem64[stack + frame.sub + KkvRecSubHdr.key]
					invoke hm.remove // advise:ignore alias-clobber
				end
			end

			// Advance off += 16 + payload_len
			t0 = mem32[stack + frame.hdr + wal.WalRecHdr.payload_len]
			a0 = mem64[stack + frame.off]
			a0 += wal.WalRecHdr.SIZE
			a0 += t0
			mem64[stack + frame.off] = a0
			goto .ko_replay

			.ko_fail_close:
			a0 = db
			invoke wal.close
			r0 = mem64[stack + frame.err]
			goto .ko_done

			.ko_replayed:
			t0 = mem64[db + Kkv.index + hm.HashMap.len]
			mem64[db + Kkv.live_count] = t0
			r0 = mem64[stack + frame.valid_recs]
			.ko_done:
		end
		ret
	end

// open(db, path, entries, cap_pow2, scratch, scratch_cap) -> recovered record count or -errno
open:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let t0 @ abi.t0, t1 @ abi.t1

		if_abi win64_x64
			mov @t0, [rsp + 40]
			mov @t1, [rsp + 48]
		elseif_arch x86_64
			mov @t0, r8
			mov @t1, r9
		elseif_arch aarch64
			mov @t0, x4
			mov @t1, x5
		end

		frame save abi.lr, abi.s0, locals(cfg: u8[32]), align 16
			let cfg_p @ abi.s0
			addr_stack @cfg_p, frame.cfg
			mem64[cfg_p + KkvOpenConfig.entries] = a2
			mem64[cfg_p + KkvOpenConfig.capacity] = a3
			mem64[cfg_p + KkvOpenConfig.scratch] = t0
			mem64[cfg_p + KkvOpenConfig.scratch_cap] = t1
			a2 = cfg_p
			invoke open_cfg // advise:ignore alias-clobber
		end
		ret
	end

// set_lz4_scratch(db: *Kkv, lz4_scratch_4k: *u32)
set_lz4_scratch:
	do
		let db @ abi.arg0, sc @ abi.arg1
		if db ~= 0 then
			mem64[db + Kkv.lz4_scratch] = sc
		end
		ret
	end

// put(db: *Kkv, key: u64, val: *const u8, val_len: usize) -> 0 or -errno
put:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0, r1 @ abi.ret1
		let db @ abi.s0, key @ abi.s1, val @ abi.s2, vlen @ abi.s3, scratch @ abi.s4

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(lz4_cfg: u8[40], flags: u64, stored_len: u64, data_cap: u64), align 16
			if a0 == 0 then
				r0 = -_ERR_EINVAL
				goto .kp_done
			end
			if a3 ~= 0 then
				if a2 == 0 then
					r0 = -_ERR_EINVAL
					goto .kp_done
				end
			end

			db = a0
			key = a1
			val = a2
			vlen = a3

			scratch = mem64[db + Kkv.scratch]
			t0 = mem64[db + Kkv.scratch_cap]
			if t0 <u KkvRecSubHdr.SIZE then
				r0 = -_ERR_ENOSPC
				goto .kp_done
			end
			t0 -= KkvRecSubHdr.SIZE
			mem64[stack + frame.data_cap] = t0

			// Reject early if index is completely full and key is not an overwrite
			t0 = mem64[db + Kkv.index + hm.HashMap.cap_mask]
			t0 += 1
			t1 = mem64[db + Kkv.index + hm.HashMap.len]
			if t1 >=u t0 then
				a0 = db
				a0 += Kkv.index
				a1 = key
				invoke hm.get // advise:ignore alias-clobber
				if r1 == 0 then
					r0 = -_ERR_ENOSPC
					goto .kp_done
				end
			end

			// Try LZ4 compression if lz4_scratch is configured and vlen > 0
			t0 = mem64[db + Kkv.lz4_scratch]
			if t0 ~= 0 then
				if vlen ~= 0 then
					mem64[stack + frame.lz4_cfg + lz4.Lz4CompressConfig.src] = val
					mem64[stack + frame.lz4_cfg + lz4.Lz4CompressConfig.src_len] = vlen
					t1 = scratch
					t1 += KkvRecSubHdr.SIZE
					mem64[stack + frame.lz4_cfg + lz4.Lz4CompressConfig.dst] = t1
					t1 = mem64[stack + frame.data_cap]
					mem64[stack + frame.lz4_cfg + lz4.Lz4CompressConfig.dst_cap] = t1
					mem64[stack + frame.lz4_cfg + lz4.Lz4CompressConfig.scratch] = t0
					addr_stack @a0, frame.lz4_cfg
					invoke lz4.compress_cfg
					if r1 == 1 then
						if r0 <u vlen then
							mem64[stack + frame.stored_len] = r0
							t0 = REC_PUT_LZ4
							mem64[stack + frame.flags] = t0
							goto .kp_emit
						end
					end
				end
			end

			// Raw path: verify vlen <= data_cap and copy value bytes to scratch + 16
			t0 = mem64[stack + frame.data_cap]
			if vlen >u t0 then
				r0 = -_ERR_ENOSPC
				goto .kp_done
			end
			a0 = val
			a1 = scratch
			a1 += KkvRecSubHdr.SIZE
			a2 = vlen
			while a2 >=u 8 do
				t0 = mem64[a0]
				mem64[a1] = t0
				a0 += 8
				a1 += 8
				a2 -= 8
			end
			while a2 ~= 0 do
				t0 = mem8[a0]
				mem8[a1] = t0:32
				a0 += 1
				a1 += 1
				a2 -= 1
			end
			mem64[stack + frame.stored_len] = vlen
			t0 = REC_PUT_RAW
			mem64[stack + frame.flags] = t0

			.kp_emit:
			// Write 16B KkvRecSubHdr at scratch
			mem64[scratch + KkvRecSubHdr.key] = key
			mem32[scratch + KkvRecSubHdr.uncompressed_len] = vlen:32
			t0 = mem64[stack + frame.stored_len]
			mem32[scratch + KkvRecSubHdr.stored_len] = t0:32

			// Append record to WAL
			a0 = db
			a1 = mem64[stack + frame.flags]
			a2 = scratch
			a3 = t0
			a3 += KkvRecSubHdr.SIZE
			invoke wal.append // advise:ignore alias-clobber
			if r0 <s 0 then
				goto .kp_done
			end

			// Update index: key -> wal_record_offset
			a2 = r0
			a0 = db
			a0 += Kkv.index
			a1 = key
			invoke hm.put // advise:ignore alias-clobber
			if r1 == 0 then
				r0 = -_ERR_ENOSPC
				goto .kp_done
			end
			t0 = mem64[db + Kkv.index + hm.HashMap.len]
			mem64[db + Kkv.live_count] = t0
			r0 = 0
			.kp_done:
		end
		ret
	end

// get(db: *Kkv, key: u64, dst: *u8, dst_cap: usize) -> (val_len, 1) or (0, 0)
get:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0, r1 @ abi.ret1
		let db @ abi.s0, key @ abi.s1, dst @ abi.s2, dst_cap @ abi.s3, scratch @ abi.s4

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(rr: u8[40], uncomp_len: u64), align 16
			if a0 == 0 then
				goto .kg_miss
			end
			db = a0
			key = a1
			dst = a2
			dst_cap = a3

			// Lookup WAL offset in index
			a0 = db
			a0 += Kkv.index
			a1 = key
			invoke hm.get // advise:ignore alias-clobber
			if r1 == 0 then
				goto .kg_miss
			end

			// Read & CRC-verify WAL record into db.scratch via 3-arg wal.read_into
			scratch = mem64[db + Kkv.scratch]
			mem64[stack + frame.rr + wal.WalReadResult.dst] = scratch
			t0 = mem64[db + Kkv.scratch_cap]
			mem64[stack + frame.rr + wal.WalReadResult.dst_cap] = t0
			a1 = r0
			a0 = db
			addr_stack @a2, frame.rr
			invoke wal.read_into // advise:ignore alias-clobber
			if r0 <s KkvRecSubHdr.SIZE then
				goto .kg_miss
			end

			// Verify KV subheader matches key and payload length
			t0 = mem64[scratch + KkvRecSubHdr.key]
			if t0 ~= key then
				goto .kg_miss
			end
			t1 = mem32[scratch + KkvRecSubHdr.uncompressed_len]
			mem64[stack + frame.uncomp_len] = t1
			a1 = mem32[scratch + KkvRecSubHdr.stored_len]
			t0 = a1
			t0 += KkvRecSubHdr.SIZE
			if t0 ~= r0 then
				goto .kg_miss
			end
			if t1 >u dst_cap then
				goto .kg_miss
			end
			if t1 ~= 0 then
				if dst == 0 then
					goto .kg_miss
				end
			end

			t0 = mem32[stack + frame.rr + wal.WalReadResult.hdr + wal.WalRecHdr.flags]
			if t0 == REC_PUT_RAW then
				if a1 ~= t1 then
					goto .kg_miss
				end
				// Copy raw value bytes to dst
				a0 = scratch
				a0 += KkvRecSubHdr.SIZE
				a2 = dst
				a3 = t1
				while a3 >=u 8 do
					t0 = mem64[a0]
					mem64[a2] = t0
					a0 += 8
					a2 += 8
					a3 -= 8
				end
				while a3 ~= 0 do
					t0 = mem8[a0]
					mem8[a2] = t0:32
					a0 += 1
					a2 += 1
					a3 -= 1
				end
				r0 = mem64[stack + frame.uncomp_len]
				r1 = 1
				goto .kg_done
			elseif t0 == REC_PUT_LZ4 then
				// Decompress LZ4 value into dst
				a0 = scratch
				a0 += KkvRecSubHdr.SIZE
				// a1 is already stored_len
				a2 = dst
				a3 = t1
				invoke lz4.decompress // advise:ignore alias-clobber
				if r1 == 0 then
					goto .kg_miss
				end
				t1 = mem64[stack + frame.uncomp_len]
				if r0 ~= t1 then
					goto .kg_miss
				end
				// r0 = uncomp_len, r1 = 1
				goto .kg_done
			end

			.kg_miss:
			r0 = 0
			r1 = 0
			.kg_done:
		end
		ret
	end

// remove(db: *Kkv, key: u64) -> 0 or -errno
remove:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let t0 @ abi.t0, r0 @ abi.ret0
		let db @ abi.s0, key @ abi.s1

		frame save abi.lr, abi.s0, abi.s1, locals(sub: u8[16]), align 16
			if a0 == 0 then
				r0 = -_ERR_EINVAL
				goto .kd_done
			end
			db = a0
			key = a1

			// Build 16B tombstone subheader
			mem64[stack + frame.sub + KkvRecSubHdr.key] = key
			t0 = 0
			mem64[stack + frame.sub + KkvRecSubHdr.uncompressed_len] = t0

			// Append REC_DELETE record to WAL
			a0 = db
			a1 = REC_DELETE
			addr_stack @a2, frame.sub
			a3 = KkvRecSubHdr.SIZE
			invoke wal.append // advise:ignore alias-clobber
			if r0 <s 0 then
				goto .kd_done
			end

			// Remove key from index
			a0 = db
			a0 += Kkv.index
			a1 = key
			invoke hm.remove // advise:ignore alias-clobber
			t0 = mem64[db + Kkv.index + hm.HashMap.len]
			mem64[db + Kkv.live_count] = t0
			r0 = 0
			.kd_done:
		end
		ret
	end

// sync(db: *Kkv) -> 0 or -errno
sync:
	do
		tail_invoke wal.sync
	end

// compact(db: *Kkv, tmp_path: *const u8, db_path: *const u8) -> live entry count or -errno
compact:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
		let db @ abi.s0, tmp_path @ abi.s1, db_path @ abi.s2, entries @ abi.s3, cap @ abi.s4

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(tmp_wal: u8[32], rr: u8[40], cfg: u8[32], err: u64, saved_lz4: u64, idx: u64), align 16
			if a0 == 0 then
				r0 = -_ERR_EINVAL
				goto .kc_done
			end
			if a1 == 0 then
				r0 = -_ERR_EINVAL
				goto .kc_done
			end
			if a2 == 0 then
				r0 = -_ERR_EINVAL
				goto .kc_done
			end

			db = a0
			tmp_path = a1
			db_path = a2

			// Remove any stale tmp_path (ignore error if missing)
			a0 = tmp_path
			invoke osfs.remove

			// Open fresh temporary WAL at tmp_path
			addr_stack @a0, frame.tmp_wal
			a1 = tmp_path
			invoke wal.open // advise:ignore alias-clobber
			if r0 <s 0 then
				goto .kc_done
			end

			// Iterate all slots in db.index and copy live (USED) records
			entries = mem64[db + Kkv.index + hm.HashMap.entries]
			cap = mem64[db + Kkv.index + hm.HashMap.cap_mask]
			cap += 1
			t0 = 0
			mem64[stack + frame.idx] = t0

			.kc_loop:
			t1 = mem64[stack + frame.idx]
			if t1 >=u cap then
				goto .kc_finish_tmp
			end
			// ep = entries + idx * 24 (HmEntry.SIZE)
			a0 = t1
			a0 <<= 1
			a0 += t1
			a0 <<= 3
			a0 += entries

			t0 = mem64[a0 + hm.HmEntry.state]
			if t0 == hm.USED then
				// Read live record from old WAL into db.scratch via 3-arg wal.read_into
				t0 = mem64[db + Kkv.scratch]
				mem64[stack + frame.rr + wal.WalReadResult.dst] = t0
				t0 = mem64[db + Kkv.scratch_cap]
				mem64[stack + frame.rr + wal.WalReadResult.dst_cap] = t0
				a1 = mem64[a0 + hm.HmEntry.val]
				a0 = db
				addr_stack @a2, frame.rr
				invoke wal.read_into // advise:ignore alias-clobber
				if r0 <s 0 then
					mem64[stack + frame.err] = r0
					goto .kc_fail_tmp
				end

				// Append record verbatim (preserving raw or LZ4 flag) to tmp_wal
				a3 = r0
				addr_stack @a0, frame.tmp_wal
				a1 = mem32[stack + frame.rr + wal.WalReadResult.hdr + wal.WalRecHdr.flags]
				a2 = mem64[db + Kkv.scratch]
				invoke wal.append // advise:ignore alias-clobber
				if r0 <s 0 then
					mem64[stack + frame.err] = r0
					goto .kc_fail_tmp
				end
			end

			t0 = mem64[stack + frame.idx]
			t0 += 1
			mem64[stack + frame.idx] = t0
			goto .kc_loop

			.kc_finish_tmp:
			// Sync and close tmp_wal
			addr_stack @a0, frame.tmp_wal
			invoke wal.sync
			if r0 <s 0 then
				mem64[stack + frame.err] = r0
				goto .kc_fail_tmp
			end
			addr_stack @a0, frame.tmp_wal
			invoke wal.close
			if r0 <s 0 then
				mem64[stack + frame.err] = r0
				goto .kc_unlink_tmp
			end

			// Atomically replace db_path with tmp_path
			a0 = tmp_path
			a1 = db_path
			invoke _rename_file // advise:ignore alias-clobber
			if r0 <s 0 then
				mem64[stack + frame.err] = r0
				goto .kc_unlink_tmp
			end

			// Close old WAL and reopen + rebuild index from compacted db_path via 3-arg open_cfg
			t0 = mem64[db + Kkv.lz4_scratch]
			mem64[stack + frame.saved_lz4] = t0
			mem64[stack + frame.cfg + KkvOpenConfig.entries] = entries
			mem64[stack + frame.cfg + KkvOpenConfig.capacity] = cap
			t0 = mem64[db + Kkv.scratch]
			mem64[stack + frame.cfg + KkvOpenConfig.scratch] = t0
			t0 = mem64[db + Kkv.scratch_cap]
			mem64[stack + frame.cfg + KkvOpenConfig.scratch_cap] = t0

			a0 = db
			invoke wal.close

			a0 = db
			a1 = db_path
			addr_stack @a2, frame.cfg
			invoke open_cfg // advise:ignore alias-clobber
			// Always restore caller's lz4_scratch setting
			t0 = mem64[stack + frame.saved_lz4]
			mem64[db + Kkv.lz4_scratch] = t0
			if r0 <s 0 then
				goto .kc_done
			end
			r0 = mem64[db + Kkv.live_count]
			goto .kc_done

			.kc_fail_tmp:
			addr_stack @a0, frame.tmp_wal
			invoke wal.close
			.kc_unlink_tmp:
			a0 = tmp_path
			invoke osfs.remove
			r0 = mem64[stack + frame.err]
			.kc_done:
		end
		ret
	end

// close(db: *Kkv) -> 0 or -errno
close:
	do
		tail_invoke wal.close
	end

end
