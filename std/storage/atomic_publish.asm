// std/storage/atomic_publish.asm — Layer 2: Bidirectional Jailed Crash-Safe File I/O, Intent WAL & Bounded Zlib
// Dependencies: std/abi/linux.asm, std/mem.asm, std/os/{linux,fs,vm}.asm, std/storage/wal.asm, std/compress/deflate.asm
// Regions: rodata, text (0 bytes emitted on import; 100% portable dual-arch sysv_x64 & aapcs64, pin-safe)
//
// Features:
//   - Jailed read_jailed_bounded (openat2 RESOLVE_BENEATH|RESOLVE_NO_SYMLINKS|RESOLVE_NO_MAGICLINKS, exact ERR_CAP guard)
//   - Jailed publish_jailed_atomic (mkdirat intermediate dirs, symlink TOCTOU check, tmp write+fsync, atomic renameat2)
//   - Crash-safe PREPARED->COMMITTED->APPLIED CRC32C WAL1 intent log with torn-tail recovery & O(1) clean compaction
//   - Bidirectional bounded zlib compression (zlib_compress_bounded) & streaming bomb-guarded inflate (bomb_guard_zlib_inflate)

module_version 1, 0, 0

import "std/abi/linux.asm" as sys
import "std/mem.hydro" as mem
import "std/os/linux.asm" as linux
import "std/os/fs.asm" as os_fs
import "std/os/vm.asm" as vm
import "std/storage/wal.asm" as wal
import "std/compress/deflate.hydro" as def

// ---- Status Codes ----
OK          = 0
ERR_IO      = -1
ERR_INVALID = -2
ERR_CAP     = -3
ERR_PARSE   = -4
ERR_OOM     = -5

// ---- Intent WAL Phase Flags ----
enum WalPhase
	PREPARED = 1
	COMMITTED
	APPLIED
end

// ---- On-Disk Intent Payload (64 bytes, CRC32C-protected inside WAL1 record) ----
struct IntentRecord, layout=c
	rev_id:   u64                       // +0
	phase:    u32                       // +8   WalPhase.*
	path_len: u32                       // +12
	path:     u8[48]                    // +16..63 truncated relative artifact path
end
assert IntentRecord.SIZE == 64

// ---- Caller-Owned Intent WAL State (112 bytes) ----
struct IntentWal, layout=c
	wal_st:           u8[32]            // +0   wal.Wal
	recovered_recs:   u64               // +32  valid records recovered at startup
	truncated_tail:   u64               // +40  1 if unclean torn tail was truncated
	last_prepared:    u64               // +48
	last_committed:   u64               // +56
	last_applied:     u64               // +64
	open_ok:          u32               // +72  1 if active
	incomplete_count: u32               // +76  recovered PREPARED without APPLIED
	dir_name:         u8[32]            // +80..111 NUL-terminated WAL subdir (default ".wal")
end
assert IntentWal.SIZE == 112

// ---- Contracts ----

// hydro: function open_dir(iw: *IntentWal, root_fd: i64, dir_name_z: *const u8): i64
contract open_dir
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 1472
	stack_net 0
end

// hydro: function open(iw: *IntentWal, root_fd: i64): i64
contract open
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 1536
	stack_net 0
end

// hydro: function close(iw: *IntentWal)
contract close
	inputs    abi.arg0
	outputs   none
	clobbers  abi.volatile_gp, flags
	stack_max 64
	stack_net 0
end

contract _log_ex
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 688
	stack_net 0
end

// hydro: function log(iw: *IntentWal, phase: u32, rev_id: u64, path_ptr: *const u8, path_len: u64): i64
contract log
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 704
	stack_net 0
end

// hydro: function zlib_compress_bounded(src: *const u8, src_len: u64, dst: *u8, dst_cap: u64): (u64, i64)
contract zlib_compress_bounded
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   abi.ret0, abi.ret1
	clobbers  abi.volatile_gp, flags
	stack_max 512
	stack_net 0
end

// hydro: function bomb_guard_zlib_inflate(src: *const u8, src_len: u64, dst: *u8, dst_cap: u64, max_ratio: u64): (u64, i64)
contract bomb_guard_zlib_inflate
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4
	outputs   abi.ret0, abi.ret1
	clobbers  abi.volatile_gp, flags
	stack_max 640
	stack_net 0
end

// hydro: function read_jailed_bounded(root_fd: i64, path_z: *const u8, dst: *u8, dst_cap: u64): (u64, i64)
contract read_jailed_bounded
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   abi.ret0, abi.ret1
	clobbers  abi.volatile_gp, flags
	stack_max 512
	stack_net 0
end

// hydro: function publish_jailed_atomic(iw_or_0: *IntentWal, root_fd: i64, path_z: *const u8, data: *const u8, data_len: u64, rev_id: u64): i64
contract publish_jailed_atomic
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 1152
	stack_net 0
end

region rodata
s_def_dir:   byte ".wal", 0
s_wal_name:  byte "intent.wal", 0
s_tmp_name:  byte "tmp_pub", 0
end

region text

// ---- 1. Crash-Safe Intent WAL Open, Recovery & Clean Compaction ----

// open_dir(arg0=*IntentWal, arg1=root_fd, arg2=dir_name_z_or_0) -> ret0=OK / ERR_IO / ERR_INVALID
align 4
open_dir:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4
		let r0 @ abi.ret0
		let t0 @ abi.t0, t1 @ abi.t1

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, locals(hdr: u8[16], rec: u8[64], scr: u8[256], how: u8[24], pbuf: u8[64], pending: u64[32], off: u64, end_off: u64, fd_l: i64, dlen: u64), align 16
			let iw @ abi.s0, rfd @ abi.s1, pend_n @ abi.s2, pend_ovf @ abi.s3
			iw = a0
			rfd = a1

			// Save dir_name_z temporarily in pend_n before zeroing IntentWal
			pend_n = a2
			if pend_n == 0 then
				addr @pend_n, s_def_dir
			end

			// Validate dir_name_z: 1..30 bytes, no '/', not "." or ".."
			t0 = 0
			while t0 <u 31 do
				t1 = mem8[pend_n + t0]
				if t1 == 0 then
					break
				end
				if t1 == '/' then
					t0 = 0
					break
				end
				t0 += 1
			end
			if t0 == 0 then
				r0 = ERR_INVALID
			elseif t0 >=u 31 then
				r0 = ERR_INVALID
			else
				// Reject "." and ".."
				t1 = 1
				if t0 == 1 then
					a0 = mem8[pend_n]
					if a0 == '.' then
						t1 = 0
					end
				elseif t0 == 2 then
					a0 = mem8[pend_n]
					if a0 == '.' then
						a0 = mem8[pend_n + 1]
						if a0 == '.' then
							t1 = 0
						end
					end
				end
				if t1 == 0 then
					r0 = ERR_INVALID
				else
					mem64[stack + frame.dlen] = t0
					a0 = iw
					a1 = IntentWal.SIZE
					invoke mem.zero

					// Copy dir_name into iw.dir_name
					a0 = iw
					a0 += IntentWal.dir_name
					a1 = pend_n
					a2 = mem64[stack + frame.dlen]
					invoke mem.copy
					t0 = mem64[stack + frame.dlen]
					a0 = iw
					a0 += IntentWal.dir_name
					t1 = 0
					mem8[a0 + t0] = t1

					// Open dir_name strictly beneath root_fd via openat2 (creating on -ENOENT; prevents symlink traversal!)
					addr_stack @t0, frame.how
					movi @t1, sys.O_RDONLY | sys.O_DIRECTORY | sys.O_CLOEXEC
					mem64[t0 + sys.OpenHow.flags] = t1
					t1 = 0
					mem64[t0 + sys.OpenHow.mode] = t1
					t1 = sys.RESOLVE_BENEATH | sys.RESOLVE_NO_MAGICLINKS | sys.RESOLVE_NO_SYMLINKS
					mem64[t0 + sys.OpenHow.resolve] = t1

					a0 = rfd
					a1 = iw
					a1 += IntentWal.dir_name
					addr_stack @a2, frame.how
					a3 = sys.OpenHow.SIZE
					invoke os_fs.openat2
					if r0 <s 0 then
						t1 = -sys.ENOENT
						if r0 == t1 then
							a0 = rfd
							a1 = iw
							a1 += IntentWal.dir_name
							a2 = 493            // 0755
							invoke os_fs.mkdirat
							a0 = rfd
							a1 = iw
							a1 += IntentWal.dir_name
							addr_stack @a2, frame.how
							a3 = sys.OpenHow.SIZE
							invoke os_fs.openat2
						end
					end
					if r0 <s 0 then
						r0 = ERR_IO
					else
						// Reuse pend_n as verified jailed wdir_fd until WAL replay
						pend_n = r0

						// Unlink any stale temp file strictly relative to verified wdir_fd
						a0 = pend_n
						addr @a1, s_tmp_name
						a2 = 0
						invoke os_fs.unlinkat

						// Open "intent.wal" strictly beneath verified wdir_fd via openat2
						addr_stack @t0, frame.how
						movi @t1, sys.O_RDWR | sys.O_CREAT | sys.O_CLOEXEC
						mem64[t0 + sys.OpenHow.flags] = t1
						t1 = 420                // 0644
						mem64[t0 + sys.OpenHow.mode] = t1
						t1 = sys.RESOLVE_BENEATH | sys.RESOLVE_NO_MAGICLINKS | sys.RESOLVE_NO_SYMLINKS
						mem64[t0 + sys.OpenHow.resolve] = t1

						a0 = pend_n
						addr @a1, s_wal_name
						addr_stack @a2, frame.how
						a3 = sys.OpenHow.SIZE
						invoke os_fs.openat2
						mem64[stack + frame.fd_l] = r0

						// Close verified wdir_fd before continuing
						a0 = pend_n
						invoke linux.close

						r0 = mem64[stack + frame.fd_l]
						if r0 <s 0 then
							r0 = ERR_IO
						else
							a0 := r0
							a1 = 0
							a2 = sys.SEEK_END
							invoke os_fs.seek
							if r0 <s 0 then
								a0 = mem64[stack + frame.fd_l]
								invoke linux.close
								r0 = ERR_IO
							else
								t0 = mem64[stack + frame.fd_l]
								mem64[iw + wal.Wal.fd] = t0
								mem64[iw + wal.Wal.write_off] = r0
								t0 = 0
								mem64[iw + wal.Wal.valid_records] = t0
								mem64[iw + wal.Wal.truncated_tail] = t0

								// Recover & truncate any torn tail using CRC32C wal.recover
								a0 = iw
								addr_stack @a1, frame.scr
								a2 = 256
								invoke wal.recover
								if r0 <s 0 then
									a0 = iw
									invoke wal.close
									r0 = ERR_IO
								else
									t0 = mem64[iw + wal.Wal.valid_records]
									mem64[iw + IntentWal.recovered_recs] = t0
									t0 = mem64[iw + wal.Wal.truncated_tail]
									mem64[iw + IntentWal.truncated_tail] = t0
									t0 = mem64[iw + wal.Wal.write_off]
									mem64[stack + frame.end_off] = t0

									// Replay recovered records with per-intent (rev_id) pending tracking
									t0 = 0
									mem64[stack + frame.off] = t0
									pend_n = 0
									pend_ovf = 0
									t1 = mem64[stack + frame.end_off]
									while t0 <u t1 do
										a0 = iw
										a1 = t0
										addr_stack @a2, frame.hdr
										addr_stack @a3, frame.rec
										a4 = IntentRecord.SIZE
										invoke wal.read_at
										if r0 <s 0 then
											break
										end
										a4 = r0
										addr_stack @a0, frame.hdr
										a1 = mem32[a0 + wal.WalRecHdr.payload_len]
										t0 = mem64[stack + frame.off]
										t0 += wal.WalRecHdr.SIZE
										t0 += a1
										mem64[stack + frame.off] = t0

										if a4 >=s IntentRecord.SIZE then
											addr_stack @a0, frame.rec
											a1 = mem32[a0 + IntentRecord.phase]
											a2 = mem64[a0 + IntentRecord.rev_id]
											match a1
												when WalPhase.PREPARED then
													mem64[iw + IntentWal.last_prepared] = a2
													if pend_n <u 32 then
														addr_stack @a3, frame.pending
														t1 = pend_n
														t1 <<= 3
														mem64[a3 + t1] = a2
														pend_n += 1
													else
														pend_ovf += 1
													end
												when WalPhase.COMMITTED then
													mem64[iw + IntentWal.last_committed] = a2
												when WalPhase.APPLIED then
													mem64[iw + IntentWal.last_applied] = a2
													addr_stack @a3, frame.pending
													a4 = 0
													while a4 <u pend_n do
														t1 = a4
														t1 <<= 3
														a0 = mem64[a3 + t1]
														if a0 == a2 then
															pend_n -= 1
															if a4 <u pend_n then
																a0 = pend_n
																a0 <<= 3
																a0 = mem64[a3 + a0]
																mem64[a3 + t1] = a0
															end
															break
														end
														a4 += 1
													end
											end
										end

										t1 = mem64[stack + frame.end_off]
									end

									pend_n += pend_ovf
									mem32[iw + IntentWal.incomplete_count] = pend_n:32
									// Compact cleanly-applied WAL once >= 4096 B so workspace startup stays O(1)
									if pend_n == 0 then
										t0 = mem64[iw + IntentWal.truncated_tail]
										if t0 == 0 then
											t0 = mem64[stack + frame.end_off]
											movi @t1, 4096
											if t0 >=u t1 then
												a0 = mem64[iw + wal.Wal.fd]
												a1 = 0
												invoke os_fs.ftruncate
												if r0 == 0 then
													t0 = 0
													mem64[iw + wal.Wal.write_off] = t0
												end
											end
										end
									end
									t0 = 1
									mem32[iw + IntentWal.open_ok] = t0:32
									r0 = OK
								end
							end
						end
					end
				end
			end
		end
		ret
	end

// open(arg0=*IntentWal, arg1=root_fd) -> ret0=OK / ERR_IO (uses default ".wal" directory)
align 4
open:
	do
		let a2 @ abi.arg2
		frame save abi.lr, align 16
			a2 = 0
			invoke open_dir
		end
		ret
	end

// close(arg0=*IntentWal)
align 4
close:
	do
		let a0 @ abi.arg0, t0 @ abi.t0
		frame save abi.lr, abi.s0, align 16
			let iw @ abi.s0
			iw = a0
			t0 = mem32[iw + IntentWal.open_ok]
			if t0 ~= 0 then
				a0 = iw
				invoke wal.close
				t0 = 0
				mem32[iw + IntentWal.open_ok] = t0:32
			end
		end
		ret
	end

// _log_ex(arg0=*IntentWal, arg1=phase, arg2=rev_id, arg3=path_ptr, arg4=path_len, arg5=do_sync) -> ret0=OK / ERR_IO
align 4
_log_ex:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
		let r0 @ abi.ret0
		let t0 @ abi.t0

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(rec: u8[64], do_sync: u64), align 16
			let iw @ abi.s0, ph @ abi.s1, rid @ abi.s2, pptr @ abi.s3, plen @ abi.s4
			iw = a0
			ph = a1
			rid = a2
			pptr = a3
			plen = a4
			mem64[stack + frame.do_sync] = a5

			t0 = mem32[iw + IntentWal.open_ok]
			if t0 == 0 then
				r0 = OK
			else
				addr_stack @a0, frame.rec
				a1 = IntentRecord.SIZE
				invoke mem.zero

				addr_stack @t0, frame.rec
				mem64[t0 + IntentRecord.rev_id] = rid
				mem32[t0 + IntentRecord.phase] = ph:32
				if plen >u 47 then
					plen = 47
				end
				mem32[t0 + IntentRecord.path_len] = plen:32
				if pptr ~= 0 then
					if plen >u 0 then
						a0 = t0
						a0 += IntentRecord.path
						a1 = pptr
						a2 = plen
						invoke mem.copy
					end
				end

				a0 = iw
				a1 = ph
				addr_stack @a2, frame.rec
				a3 = IntentRecord.SIZE
				invoke wal.append
				if r0 <s 0 then
					r0 = ERR_IO
				else
					t0 = mem64[stack + frame.do_sync]
					if t0 ~= 0 then
						a0 = iw
						invoke wal.sync
						if r0 <s 0 then
							r0 = ERR_IO
						else
							r0 = OK
						end
					else
						r0 = OK
					end
				end
			end
		end
		ret
	end

// log(arg0=*IntentWal, arg1=phase, arg2=rev_id, arg3=path_ptr, arg4=path_len) -> ret0=OK / ERR_IO
align 4
log:
	do
		let a5 @ abi.arg5
		frame save abi.lr, align 16
			a5 = 1
			invoke _log_ex
		end
		ret
	end

// ---- 2. Bidirectional Bounded Zlib Compression & Bomb-Guarded Inflation ----

// zlib_compress_bounded(arg0=src_ptr, arg1=src_len, arg2=dst_ptr, arg3=dst_cap) -> (ret0=out_len, ret1=OK|ERR_*)
align 4
zlib_compress_bounded:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4
		let r0 @ abi.ret0, r1 @ abi.ret1

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, locals(scr_p: u64), align 16
			let src @ abi.s0, slen @ abi.s1, dst @ abi.s2, dcap @ abi.s3
			src = a0
			slen = a1
			dst = a2
			dcap = a3

			movi @a0, def.DEFLATE_SCRATCH_BYTES
			invoke vm.alloc_rw
			if r0 == 0 then
				r0 = 0
				r1 = ERR_OOM
			else
				mem64[stack + frame.scr_p] = r0
				a0 = src
				a1 = slen
				a2 = dst
				a3 = dcap
				a4 = mem64[stack + frame.scr_p]
				invoke def.zlib_compress
				src = r0
				slen = r1

				a0 = mem64[stack + frame.scr_p]
				movi @a1, def.DEFLATE_SCRATCH_BYTES
				invoke vm.free

				if slen ~= 0 then
					r0 = src
					r1 = OK
				else
					r0 = 0
					r1 = ERR_CAP
				end
			end
		end
		ret
	end

// bomb_guard_zlib_inflate(arg0=src_ptr, arg1=src_len, arg2=dst_ptr, arg3=dst_cap, arg4=max_ratio)
//   -> (ret0=out_len, ret1=OK | ERR_CAP | ERR_PARSE | ERR_OOM)
align 4
bomb_guard_zlib_inflate:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
		let r0 @ abi.ret0, r1 @ abi.ret1
		let t0 @ abi.t0, t1 @ abi.t1

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(scr_p: u64), align 16
			let src @ abi.s0, slen @ abi.s1, dst @ abi.s2, dcap @ abi.s3, ratio @ abi.s4
			src = a0
			slen = a1
			dst = a2
			dcap = a3
			ratio = a4

			movi @a0, def.BOUNDED_SCRATCH_BYTES
			invoke vm.alloc_rw
			if r0 == 0 then
				r0 = 0
				r1 = ERR_OOM
			else
				mem64[stack + frame.scr_p] = r0
				a0 = src
				a1 = slen
				a2 = dst
				a3 = dcap
				a4 = ratio
				a5 = mem64[stack + frame.scr_p]
				invoke def.zlib_decompress_bounded
				src = r0

				a0 = mem64[stack + frame.scr_p]
				movi @a1, def.BOUNDED_SCRATCH_BYTES
				invoke vm.free

				if src >=s 0 then
					r0 = src
					r1 = OK
				else
					r0 = 0
					t0 = def.ERR_BOMB
					t1 = def.ERR_OVERFLOW
					if src == t0 then
						r1 = ERR_CAP
					elseif src == t1 then
						r1 = ERR_CAP
					else
						r1 = ERR_PARSE
					end
				end
			end
		end
		ret
	end

// ---- 3. Jailed Bounded File Reader (openat2 RESOLVE_BENEATH|RESOLVE_NO_SYMLINKS) ----

// read_jailed_bounded(arg0=root_fd, arg1=path_z, arg2=dst_ptr, arg3=dst_cap) -> (ret0=bytes_read, ret1=OK|ERR_*)
align 4
read_jailed_bounded:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
		let r0 @ abi.ret0, r1 @ abi.ret1
		let t0 @ abi.t0, t1 @ abi.t1

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(how: u8[24], probe: u8[8], fd: i64, st: i64), align 16
			let rfd @ abi.s0, pathp @ abi.s1, dstp @ abi.s2, dcap @ abi.s3, cur @ abi.s4
			rfd = a0
			pathp = a1
			dstp = a2
			dcap = a3
			cur = 0
			t0 = -1
			mem64[stack + frame.fd] = t0
			t0 = ERR_IO
			mem64[stack + frame.st] = t0

			// 1. Validate root_fd, path_z (1..4095, no leading/trailing '/', no empty/".." segments, final != ".")
			t0 = 1
			if rfd <s 0 then
				t0 = 0
			elseif pathp == 0 then
				t0 = 0
			elseif dcap ~= 0 then
				if dstp == 0 then
					t0 = 0
				end
			end

			a1 = 0
			if t0 ~= 0 then
				movi @t1, 4096
				while a1 <u t1 do
					a2 = mem8[pathp + a1]
					if a2 == 0 then
						break
					end
					a1 += 1
				end
				if a1 == 0 then
					t0 = 0
				elseif a1 >=u t1 then
					t0 = 0
				else
					a2 = mem8[pathp]
					if a2 == '/' then
						t0 = 0
					else
						a3 = a1
						a3 -= 1
						a2 = mem8[pathp + a3]
						if a2 == '/' then
							t0 = 0
						end
					end
				end
			end

			if t0 ~= 0 then
				a2 = 0                      // pos
				while a2 <u a1 do
					a3 = a2                 // seg_s
					while a2 <u a1 do
						a4 = mem8[pathp + a2]
						if a4 == '/' then
							break
						end
						a2 += 1
					end
					a4 = a2
					a4 -= a3                // seg_len
					if a4 == 0 then
						t0 = 0
						break
					elseif a4 >u 255 then
						t0 = 0
						break
					elseif a4 == 2 then
						a5 = mem8[pathp + a3]
						if a5 == '.' then
							t1 = a3
							t1 += 1
							a5 = mem8[pathp + t1]
							if a5 == '.' then
								t0 = 0
								break
							end
						end
					end
					if a2 == a1 then
						if a4 == 1 then
							a5 = mem8[pathp + a3]
							if a5 == '.' then
								t0 = 0
								break
							end
						end
					else
						a2 += 1
					end
				end
			end

			if t0 == 0 then
				t1 = ERR_INVALID
				mem64[stack + frame.st] = t1
			else
				// 2. Open strictly beneath root_fd via openat2
				addr_stack @a2, frame.how
				movi @t1, sys.O_RDONLY | sys.O_CLOEXEC
				mem64[a2 + sys.OpenHow.flags] = t1
				t1 = 0
				mem64[a2 + sys.OpenHow.mode] = t1
				t1 = sys.RESOLVE_BENEATH | sys.RESOLVE_NO_MAGICLINKS | sys.RESOLVE_NO_SYMLINKS
				mem64[a2 + sys.OpenHow.resolve] = t1

				a0 = rfd
				a1 = pathp
				a3 = sys.OpenHow.SIZE
				invoke os_fs.openat2
				if r0 >=s 0 then
					mem64[stack + frame.fd] = r0
					// 3. Read up to dcap bytes (handling partial reads + EINTR)
					t0 = 1
					while cur <u dcap do
						a0 = mem64[stack + frame.fd]
						a1 = dstp
						a1 += cur
						a2 = dcap
						a2 -= cur
						invoke linux.read
						if r0 >s 0 then
							cur += r0
						elseif r0 == 0 then
							break
						else
							t1 = -sys.EINTR
							if r0 ~= t1 then
								t0 = 0
								break
							end
						end
					end
					// 4. Probe 1 extra byte when buffer filled so oversized files return ERR_CAP (never truncate!)
					if t0 ~= 0 then
						if cur == dcap then
							while t0 ~= 0 do
								a0 = mem64[stack + frame.fd]
								addr_stack @a1, frame.probe
								a2 = 1
								invoke linux.read
								if r0 >s 0 then
									t1 = ERR_CAP
									mem64[stack + frame.st] = t1
									cur = 0
									t0 = 0
									break
								elseif r0 == 0 then
									break
								else
									t1 = -sys.EINTR
									if r0 ~= t1 then
										t0 = 0
										break
									end
								end
							end
						end
					end
					if t0 ~= 0 then
						t1 = OK
						mem64[stack + frame.st] = t1
					end
					a0 = mem64[stack + frame.fd]
					invoke linux.close
				end
			end

			r0 = cur
			r1 = mem64[stack + frame.st]
		end
		ret
	end

// ---- 4. Atomic Jailed Temp-File Publisher (openat2 + mkdirat + fsync + renameat2 + Intent WAL) ----

// publish_jailed_atomic(arg0=*IntentWal_or_0, arg1=root_fd, arg2=path_z_ptr, arg3=data_ptr, arg4=data_len, arg5=rev_id)
//   -> ret0=OK / ERR_IO / ERR_INVALID
align 4
publish_jailed_atomic:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
		let r0 @ abi.ret0
		let t0 @ abi.t0, t1 @ abi.t1

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(seg_buf: u8[256], how: u8[24], probe: u8[8], path_p: u64, path_l: u64, data_p: u64, data_l: u64, rev_id: u64, base_p: u64, wdir_p: u64, tmp_fd: i64, seg_start: u64, parent_end: u64, ok: u64, status: i64), align 16
			let iw @ abi.s0, rfd @ abi.s1, pfd @ abi.s2, wdir_fd @ abi.s3, cur @ abi.s4
			iw = a0
			rfd = a1
			mem64[stack + frame.path_p] = a2
			mem64[stack + frame.data_p] = a3
			mem64[stack + frame.data_l] = a4
			mem64[stack + frame.rev_id] = a5
			pfd = -1
			wdir_fd = -1
			t0 = -1
			mem64[stack + frame.tmp_fd] = t0
			t0 = 1
			mem64[stack + frame.ok] = t0
			t0 = ERR_IO
			mem64[stack + frame.status] = t0

			// Choose staging dir name: iw.dir_name if iw != 0 && dir_name[0] != 0, else ".wal"
			addr @t0, s_def_dir
			if iw ~= 0 then
				t1 = mem8[iw + IntentWal.dir_name]
				if t1 ~= 0 then
					t0 = iw
					t0 += IntentWal.dir_name
				end
			end
			mem64[stack + frame.wdir_p] = t0

			// 1. Validate root_fd, pointers, path length (1..4095), and every path segment
			a0 = mem64[stack + frame.path_p]
			a1 = mem64[stack + frame.data_p]
			a2 = mem64[stack + frame.data_l]
			t0 = 1
			if rfd <s 0 then
				t0 = 0
			elseif a0 == 0 then
				t0 = 0
			elseif a2 ~= 0 then
				if a1 == 0 then
					t0 = 0
				end
			end

			if t0 ~= 0 then
				cur = 0
				movi @t1, 4096
				while cur <u t1 do
					a1 = mem8[a0 + cur]
					if a1 == 0 then
						break
					end
					cur += 1
				end
				if cur == 0 then
					t0 = 0
				elseif cur >=u t1 then
					t0 = 0
				else
					mem64[stack + frame.path_l] = cur
					a1 = mem8[a0]
					if a1 == '/' then
						t0 = 0
					else
						a2 = cur
						a2 -= 1
						a1 = mem8[a0 + a2]
						if a1 == '/' then
							t0 = 0
						end
					end
				end
			end

			// Validate every segment: non-empty, <= 255 bytes, no "..", final segment != "."
			if t0 ~= 0 then
				a0 = mem64[stack + frame.path_p]
				a1 = mem64[stack + frame.path_l]
				a2 = 0
				while a2 <u a1 do
					a3 = a2
					while a2 <u a1 do
						a4 = mem8[a0 + a2]
						if a4 == '/' then
							break
						end
						a2 += 1
					end
					a4 = a2
					a4 -= a3
					if a4 == 0 then
						t0 = 0
						break
					elseif a4 >u 255 then
						t0 = 0
						break
					elseif a4 == 2 then
						a5 = mem8[a0 + a3]
						if a5 == '.' then
							t1 = a3
							t1 += 1
							a5 = mem8[a0 + t1]
							if a5 == '.' then
								t0 = 0
								break
							end
						end
					end
					if a2 == a1 then
						if a4 == 1 then
							a5 = mem8[a0 + a3]
							if a5 == '.' then
								t0 = 0
								break
							end
						end
						a5 = a0
						a5 += a3
						mem64[stack + frame.base_p] = a5
						mem64[stack + frame.parent_end] = a3
					else
						a2 += 1
					end
				end
			end
			mem64[stack + frame.ok] = t0
			if t0 == 0 then
				t1 = ERR_INVALID
				mem64[stack + frame.status] = t1
			end

			// 2 & 3. Walk & create missing intermediate parent dirs safely beneath root_fd
			if t0 ~= 0 then
				pfd = rfd
				cur = 0
				a1 = mem64[stack + frame.parent_end]
				while cur <u a1 do
					mem64[stack + frame.seg_start] = cur
					a0 = mem64[stack + frame.path_p]
					while cur <u a1 do
						t1 = mem8[a0 + cur]
						if t1 == '/' then
							break
						end
						cur += 1
					end
					a2 = mem64[stack + frame.seg_start]
					a3 = cur
					a3 -= a2
					cur += 1

					t1 = 1
					if a3 == 1 then
						a4 = mem8[a0 + a2]
						if a4 == '.' then
							t1 = 0
						end
					end

					if t1 ~= 0 then
						addr_stack @a4, frame.seg_buf
						a5 = 0
						while a5 <u a3 do
							t1 = a2
							t1 += a5
							t1 = mem8[a0 + t1]
							mem8[a4 + a5] = t1
							a5 += 1
						end
						t1 = 0
						mem8[a4 + a3] = t1

						addr_stack @a2, frame.how
						movi @t1, sys.O_RDONLY | sys.O_DIRECTORY | sys.O_CLOEXEC
						mem64[a2 + sys.OpenHow.flags] = t1
						t1 = 0
						mem64[a2 + sys.OpenHow.mode] = t1
						t1 = sys.RESOLVE_BENEATH | sys.RESOLVE_NO_MAGICLINKS | sys.RESOLVE_NO_SYMLINKS
						mem64[a2 + sys.OpenHow.resolve] = t1

						a0 = pfd
						addr_stack @a1, frame.seg_buf
						a3 = sys.OpenHow.SIZE
						invoke os_fs.openat2
						if r0 <s 0 then
							t1 = -sys.ENOENT
							if r0 == t1 then
								a0 = pfd
								addr_stack @a1, frame.seg_buf
								a2 = 493
								invoke os_fs.mkdirat
								t1 = -sys.EEXIST
								if r0 <s 0 then
									if r0 ~= t1 then
										t1 = 0
										mem64[stack + frame.ok] = t1
										break
									end
								end
								a0 = pfd
								addr_stack @a1, frame.seg_buf
								addr_stack @a2, frame.how
								a3 = sys.OpenHow.SIZE
								invoke os_fs.openat2
								if r0 <s 0 then
									t1 = 0
									mem64[stack + frame.ok] = t1
									break
								end
							else
								t1 = 0
								mem64[stack + frame.ok] = t1
								break
							end
						end

						a5 = r0
						if pfd ~= rfd then
							a0 = pfd
							invoke linux.close
						end
						pfd = a5
					end
					a1 = mem64[stack + frame.parent_end]
				end
			end

			// Reject existing symlink target before staging
			t0 = mem64[stack + frame.ok]
			if t0 ~= 0 then
				a0 = pfd
				a1 = mem64[stack + frame.base_p]
				addr_stack @a2, frame.probe
				a3 = 1
				invoke os_fs.readlinkat
				if r0 >=s 0 then
					t1 = 0
					mem64[stack + frame.ok] = t1
				end
			end

			// 4. Log WalPhase.PREPARED (synced with APPLIED barrier)
			t0 = mem64[stack + frame.ok]
			if t0 ~= 0 then
				if iw ~= 0 then
					a0 = iw
					a1 = WalPhase.PREPARED
					a2 = mem64[stack + frame.rev_id]
					a3 = mem64[stack + frame.path_p]
					a4 = mem64[stack + frame.path_l]
					a5 = 0
					invoke _log_ex
					if r0 ~= OK then
						t1 = 0
						mem64[stack + frame.ok] = t1
					end
				end
			end

			// 5. Ensure staging dir exists beneath root_fd & open as jailed dirfd
			t0 = mem64[stack + frame.ok]
			if t0 ~= 0 then
				addr_stack @a2, frame.how
				movi @t1, sys.O_RDONLY | sys.O_DIRECTORY | sys.O_CLOEXEC
				mem64[a2 + sys.OpenHow.flags] = t1
				t1 = 0
				mem64[a2 + sys.OpenHow.mode] = t1
				t1 = sys.RESOLVE_BENEATH | sys.RESOLVE_NO_MAGICLINKS | sys.RESOLVE_NO_SYMLINKS
				mem64[a2 + sys.OpenHow.resolve] = t1

				a0 = rfd
				a1 = mem64[stack + frame.wdir_p]
				a3 = sys.OpenHow.SIZE
				invoke os_fs.openat2
				if r0 <s 0 then
					t1 = -sys.ENOENT
					if r0 == t1 then
						a0 = rfd
						a1 = mem64[stack + frame.wdir_p]
						a2 = 493
						invoke os_fs.mkdirat
						a0 = rfd
						a1 = mem64[stack + frame.wdir_p]
						addr_stack @a2, frame.how
						a3 = sys.OpenHow.SIZE
						invoke os_fs.openat2
					end
				end
				if r0 <s 0 then
					t1 = 0
					mem64[stack + frame.ok] = t1
				else
					wdir_fd = r0
				end
			end

			// Write all bytes to <wdir>/tmp_pub, fsync data, close
			t0 = mem64[stack + frame.ok]
			if t0 ~= 0 then
				addr_stack @a2, frame.how
				movi @t1, sys.O_WRONLY | sys.O_CREAT | sys.O_TRUNC | sys.O_CLOEXEC
				mem64[a2 + sys.OpenHow.flags] = t1
				t1 = 420
				mem64[a2 + sys.OpenHow.mode] = t1
				t1 = sys.RESOLVE_BENEATH | sys.RESOLVE_NO_MAGICLINKS | sys.RESOLVE_NO_SYMLINKS
				mem64[a2 + sys.OpenHow.resolve] = t1

				a0 = wdir_fd
				addr @a1, s_tmp_name
				a3 = sys.OpenHow.SIZE
				invoke os_fs.openat2
				if r0 <s 0 then
					t1 = 0
					mem64[stack + frame.ok] = t1
				else
					mem64[stack + frame.tmp_fd] = r0
					cur = 0
					a4 = mem64[stack + frame.data_l]
					while cur <u a4 do
						a0 = mem64[stack + frame.tmp_fd]
						a1 = mem64[stack + frame.data_p]
						a1 += cur
						a2 = a4
						a2 -= cur
						invoke linux.write
						if r0 >s 0 then
							cur += r0
						elseif r0 == 0 then
							t1 = 0
							mem64[stack + frame.ok] = t1
							break
						else
							t1 = -sys.EINTR
							if r0 ~= t1 then
								t1 = 0
								mem64[stack + frame.ok] = t1
								break
							end
						end
						a4 = mem64[stack + frame.data_l]
					end

					t0 = mem64[stack + frame.ok]
					if t0 ~= 0 then
						a0 = mem64[stack + frame.tmp_fd]
						invoke os_fs.flush
						if r0 <s 0 then
							t1 = 0
							mem64[stack + frame.ok] = t1
						end
					end

					a0 = mem64[stack + frame.tmp_fd]
					invoke linux.close
					if r0 <s 0 then
						t1 = 0
						mem64[stack + frame.ok] = t1
					end
					t1 = -1
					mem64[stack + frame.tmp_fd] = t1

					t0 = mem64[stack + frame.ok]
					if t0 == 0 then
						a0 = wdir_fd
						addr @a1, s_tmp_name
						a2 = 0
						invoke os_fs.unlinkat
					end
				end
			end

			// 6. Log WalPhase.COMMITTED (synced with APPLIED barrier)
			t0 = mem64[stack + frame.ok]
			if t0 ~= 0 then
				if iw ~= 0 then
					a0 = iw
					a1 = WalPhase.COMMITTED
					a2 = mem64[stack + frame.rev_id]
					a3 = mem64[stack + frame.path_p]
					a4 = mem64[stack + frame.path_l]
					a5 = 0
					invoke _log_ex
					if r0 ~= OK then
						t1 = 0
						mem64[stack + frame.ok] = t1
						a0 = wdir_fd
						addr @a1, s_tmp_name
						a2 = 0
						invoke os_fs.unlinkat
					end
				end
			end

			// 7. Re-verify target is not a symlink & atomically rename tmp_pub -> target
			t0 = mem64[stack + frame.ok]
			if t0 ~= 0 then
				a0 = pfd
				a1 = mem64[stack + frame.base_p]
				addr_stack @a2, frame.probe
				a3 = 1
				invoke os_fs.readlinkat
				if r0 >=s 0 then
					t1 = 0
					mem64[stack + frame.ok] = t1
					a0 = wdir_fd
					addr @a1, s_tmp_name
					a2 = 0
					invoke os_fs.unlinkat
				else
					a0 = wdir_fd
					addr @a1, s_tmp_name
					a2 = pfd
					a3 = mem64[stack + frame.base_p]
					a4 = 0
					invoke os_fs.renameat2
					if r0 <s 0 then
						t1 = 0
						mem64[stack + frame.ok] = t1
						a0 = wdir_fd
						addr @a1, s_tmp_name
						a2 = 0
						invoke os_fs.unlinkat
					end
				end
			end

			// 8. Log WalPhase.APPLIED & fsync intent.wal once
			t0 = mem64[stack + frame.ok]
			if t0 ~= 0 then
				if iw ~= 0 then
					a0 = iw
					a1 = WalPhase.APPLIED
					a2 = mem64[stack + frame.rev_id]
					a3 = mem64[stack + frame.path_p]
					a4 = mem64[stack + frame.path_l]
					a5 = 1
					invoke _log_ex
					if r0 == OK then
						t1 = OK
						mem64[stack + frame.status] = t1
					end
				else
					t1 = OK
					mem64[stack + frame.status] = t1
				end
			end

			// Always close owned directory fds
			if wdir_fd >=s 0 then
				a0 = wdir_fd
				invoke linux.close
			end
			if pfd >=s 0 then
				if pfd ~= rfd then
					a0 = pfd
					invoke linux.close
				end
			end

			r0 = mem64[stack + frame.status]
		end
		ret
	end

end
