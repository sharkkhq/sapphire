// std/audio/stream.asm — Layer 1: Freestanding Audio Streaming I/O & Lock-Free SPSC PCM Ring
// Targets: All 6 ABI profiles (sysv_x64, win64_x64, darwin_x64, aapcs64, win64_a64, darwin_a64).
// Dependencies: std/audio/types.asm (L0), std/atomic.asm (L1).
// Zero OS imports, zero syscalls, zero hidden mutable globals, 0 bytes on import, pure GP (--no-simd clean).
// Pin-safe: never touches abi.s5, r15, x28, or x18. All routines take <= 4 GP arguments.

module_version 1, 0, 0

import "types.asm" as at
import "../atomic.asm" as atom

// ============================================================================
// Typed Callback Contracts for ByteSource / ByteSink Vtable Dispatch
// ============================================================================

contract cb_io_1
	callback
		inputs    abi.arg0
		outputs   abi.ret0
		clobbers  abi.volatile_gp, flags
		stack_net 0
	end

	contract cb_io_3
		callback
			inputs    abi.arg0, abi.arg1, abi.arg2
			outputs   abi.ret0
			clobbers  abi.volatile_gp, flags
			stack_net 0
		end

		// ============================================================================
		// Internal Helper Contracts
		// ============================================================================

		contract _copy_bytes
			inputs    abi.arg0, abi.arg1, abi.arg2
			outputs   none
			clobbers  abi.arg2, abi.t0, abi.t1, flags
			stack_max 0
			stack_net 0
		end

		contract _mem_source_read
			inputs    abi.arg0, abi.arg1, abi.arg2
			outputs   abi.ret0
			clobbers  abi.volatile_gp, abi.lr, flags
			stack_net 0
		end

		contract _mem_source_seek
			inputs    abi.arg0, abi.arg1, abi.arg2
			outputs   abi.ret0
			clobbers  abi.volatile_gp, flags
			stack_max 0
			stack_net 0
		end

		contract _mem_source_tell
			inputs    abi.arg0
			outputs   abi.ret0
			clobbers  flags
			stack_max 0
			stack_net 0
		end

		contract _mem_source_size
			inputs    abi.arg0
			outputs   abi.ret0
			clobbers  flags
			stack_max 0
			stack_net 0
		end

		contract _mem_sink_write
			inputs    abi.arg0, abi.arg1, abi.arg2
			outputs   abi.ret0
			clobbers  abi.volatile_gp, abi.lr, flags
			stack_net 0
		end

		contract _mem_sink_seek
			inputs    abi.arg0, abi.arg1, abi.arg2
			outputs   abi.ret0
			clobbers  abi.volatile_gp, flags
			stack_max 0
			stack_net 0
		end

		contract _mem_sink_tell
			inputs    abi.arg0
			outputs   abi.ret0
			clobbers  flags
			stack_max 0
			stack_net 0
		end

		contract _mem_sink_flush
			inputs    abi.arg0
			outputs   abi.ret0
			clobbers  flags
			stack_max 0
			stack_net 0
		end

		contract _byte_ring_read
			inputs    abi.arg0, abi.arg1, abi.arg2
			outputs   abi.ret0
			clobbers  abi.volatile_gp, abi.lr, flags
			stack_net 0
		end

		contract _byte_ring_tell
			inputs    abi.arg0
			outputs   abi.ret0
			clobbers  flags
			stack_max 0
			stack_net 0
		end

		// ============================================================================
		// Public Routine Contracts (all <= 4 GP args, pin-safe, Hydro FFI annotated)
		// ============================================================================

		// ---- 1. MemSource ----

		// hydro: function mem_source_init(ms: *at.MemSource, src: *at.ByteSource, data: *const u8, len: usize): i32
		contract mem_source_init
			inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
			outputs   abi.ret0
			clobbers  abi.t0, flags
			stack_max 0
			stack_net 0
		end

		// ---- 2. MemSink ----

		// hydro: function mem_sink_init(ms: *at.MemSink, sink: *at.ByteSink, data: *u8, cap: usize): i32
		contract mem_sink_init
			inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
			outputs   abi.ret0
			clobbers  abi.t0, flags
			stack_max 0
			stack_net 0
		end

		// ---- 3. ByteRing ----

		// hydro: function byte_ring_init(br: *at.ByteRing, src: *at.ByteSource, buf: *u8, cap: usize): i32
		contract byte_ring_init
			inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
			outputs   abi.ret0
			clobbers  abi.t0, flags
			stack_max 0
			stack_net 0
		end

		// hydro: function byte_ring_push(br: *at.ByteRing, data: *const u8, len: usize): isize
		contract byte_ring_push
			inputs    abi.arg0, abi.arg1, abi.arg2
			outputs   abi.ret0
			clobbers  abi.volatile_gp, abi.lr, flags
			stack_net 0
		end

		// hydro: function byte_ring_finish(br: *at.ByteRing)
		contract byte_ring_finish
			inputs    abi.arg0
			outputs   none
			clobbers  abi.t0, flags
			stack_max 0
			stack_net 0
		end

		// hydro: function byte_ring_available(br: *const at.ByteRing): usize
		contract byte_ring_available
			inputs    abi.arg0
			outputs   abi.ret0
			clobbers  flags
			stack_max 0
			stack_net 0
		end

		// hydro: function byte_ring_space(br: *const at.ByteRing): usize
		contract byte_ring_space
			inputs    abi.arg0
			outputs   abi.ret0
			clobbers  abi.t0, flags
			stack_max 0
			stack_net 0
		end

		// hydro: function byte_ring_reset(br: *at.ByteRing)
		contract byte_ring_reset
			inputs    abi.arg0
			outputs   none
			clobbers  abi.t0, flags
			stack_max 0
			stack_net 0
		end

		// ---- 4. ByteSource / ByteSink Convenience Helpers ----

		// hydro: function source_read(src: *at.ByteSource, dst: *u8, len: usize): isize
		contract source_read
			inputs    abi.arg0, abi.arg1, abi.arg2
			outputs   abi.ret0
			clobbers  abi.volatile_gp, abi.lr, flags
			stack_net 0
		end

		// hydro: function source_read_exact(src: *at.ByteSource, dst: *u8, len: usize): i32
		contract source_read_exact
			inputs    abi.arg0, abi.arg1, abi.arg2
			outputs   abi.ret0
			clobbers  abi.volatile_gp, abi.lr, flags
			stack_net 0
		end

		// hydro: function source_skip(src: *at.ByteSource, nbytes: u64): i32
		contract source_skip
			inputs    abi.arg0, abi.arg1
			outputs   abi.ret0
			clobbers  abi.volatile_gp, abi.lr, flags
			stack_net 0
		end

		// hydro: function source_seek(src: *at.ByteSource, offset: i64, whence: u32): i64
		contract source_seek
			inputs    abi.arg0, abi.arg1, abi.arg2
			outputs   abi.ret0
			clobbers  abi.volatile_gp, abi.lr, flags
			stack_net 0
		end

		// hydro: function source_tell(src: *at.ByteSource): i64
		contract source_tell
			inputs    abi.arg0
			outputs   abi.ret0
			clobbers  abi.volatile_gp, abi.lr, flags
			stack_net 0
		end

		// hydro: function source_size(src: *at.ByteSource): i64
		contract source_size
			inputs    abi.arg0
			outputs   abi.ret0
			clobbers  abi.volatile_gp, abi.lr, flags
			stack_net 0
		end

		// hydro: function sink_write_all(sink: *at.ByteSink, data: *const u8, len: usize): i32
		contract sink_write_all
			inputs    abi.arg0, abi.arg1, abi.arg2
			outputs   abi.ret0
			clobbers  abi.volatile_gp, abi.lr, flags
			stack_net 0
		end

		// hydro: function sink_seek(sink: *at.ByteSink, offset: i64, whence: u32): i64
		contract sink_seek
			inputs    abi.arg0, abi.arg1, abi.arg2
			outputs   abi.ret0
			clobbers  abi.volatile_gp, abi.lr, flags
			stack_net 0
		end

		// hydro: function sink_tell(sink: *at.ByteSink): i64
		contract sink_tell
			inputs    abi.arg0
			outputs   abi.ret0
			clobbers  abi.volatile_gp, abi.lr, flags
			stack_net 0
		end

		// ---- 5. Lock-Free SPSC PcmRing ----

		// hydro: function pcm_ring_init(ring: *at.PcmRing, buf: *u8, cap_frames_pow2: u64, fmt: *const at.AudioFormat): i32
		contract pcm_ring_init
			inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
			outputs   abi.ret0
			clobbers  abi.volatile_gp, abi.lr, flags
			stack_net 0
		end

		// hydro: function pcm_ring_available(ring: *const at.PcmRing): u64
		contract pcm_ring_available
			inputs    abi.arg0
			outputs   abi.ret0
			clobbers  abi.volatile_gp, abi.lr, flags
			stack_net 0
		end

		// hydro: function pcm_ring_writable(ring: *const at.PcmRing): u64
		contract pcm_ring_writable
			inputs    abi.arg0
			outputs   abi.ret0
			clobbers  abi.volatile_gp, abi.lr, flags
			stack_net 0
		end

		// hydro: function pcm_ring_write(ring: *at.PcmRing, src: *const u8, frames: u32): u32
		contract pcm_ring_write
			inputs    abi.arg0, abi.arg1, abi.arg2
			outputs   abi.ret0
			clobbers  abi.volatile_gp, abi.lr, flags
			stack_net 0
		end

		// hydro: function pcm_ring_read(ring: *at.PcmRing, dst: *u8, max_frames: u32): u32
		contract pcm_ring_read
			inputs    abi.arg0, abi.arg1, abi.arg2
			outputs   abi.ret0
			clobbers  abi.volatile_gp, abi.lr, flags
			stack_net 0
		end

		// hydro: function pcm_ring_acquire_write(ring: *at.PcmRing, max_frames: u32, out_span: *at.RingSpan): u32
		contract pcm_ring_acquire_write
			inputs    abi.arg0, abi.arg1, abi.arg2
			outputs   abi.ret0
			clobbers  abi.volatile_gp, abi.lr, flags
			stack_net 0
		end

		// hydro: function pcm_ring_commit_write(ring: *at.PcmRing, frames: u32)
		contract pcm_ring_commit_write
			inputs    abi.arg0, abi.arg1
			outputs   none
			clobbers  abi.volatile_gp, abi.lr, flags
			stack_net 0
		end

		// hydro: function pcm_ring_acquire_read(ring: *at.PcmRing, max_frames: u32, out_span: *at.RingSpan): u32
		contract pcm_ring_acquire_read
			inputs    abi.arg0, abi.arg1, abi.arg2
			outputs   abi.ret0
			clobbers  abi.volatile_gp, abi.lr, flags
			stack_net 0
		end

		// hydro: function pcm_ring_commit_read(ring: *at.PcmRing, frames: u32)
		contract pcm_ring_commit_read
			inputs    abi.arg0, abi.arg1
			outputs   none
			clobbers  abi.volatile_gp, abi.lr, flags
			stack_net 0
		end

		// hydro: function pcm_ring_reset(ring: *at.PcmRing)
		contract pcm_ring_reset
			inputs    abi.arg0
			outputs   none
			clobbers  abi.volatile_gp, abi.lr, flags
			stack_net 0
		end

		// ============================================================================
		// Region: text (Layer 1 freestanding implementation)
		// ============================================================================

		region text, align=16

		// ---- Internal Fast Byte Copy (8-byte bulk loop + byte tail) ----
		// _copy_bytes(arg0=dst, arg1=src, arg2=len)
		_copy_bytes:
			do
				let dst @ abi.arg0, src @ abi.arg1, rem @ abi.arg2
				let idx @ abi.t0, val @ abi.t1

				if rem == 0 then
					ret
				end
				idx = 0
				while rem >=u 8 do
					val = mem64[src + idx]
					mem64[dst + idx] = val
					idx += 8
					rem -= 8
				end
				while rem >u 0 do
					val = mem8[src + idx]
					mem8[dst + idx] = val
					idx += 1
					rem -= 1
				end
				ret
			end

		// ============================================================================
		// 1. MemSource Implementation
		// ============================================================================

		// mem_source_init(arg0=ms, arg1=src, arg2=data, arg3=len) -> ret0=Status
		mem_source_init:
			do
				let ms @ abi.arg0, src @ abi.arg1, data @ abi.arg2, len @ abi.arg3
				let tmp @ abi.t0, res @ abi.ret0

				if ms == 0 then
					res = at.Status.INVALID
					ret
				end
				if src == 0 then
					res = at.Status.INVALID
					ret
				end
				if len ~= 0 then
					if data == 0 then
						res = at.Status.INVALID
						ret
					end
				end

				mem64[ms + at.MemSource.data] = data
				mem64[ms + at.MemSource.len] = len
				tmp = 0
				mem64[ms + at.MemSource.pos] = tmp
				mem64[ms + 24] = tmp

				addr.near @tmp, _mem_source_read
				mem64[src + at.ByteSource.read] = tmp
				addr.near @tmp, _mem_source_seek
				mem64[src + at.ByteSource.seek] = tmp
				addr.near @tmp, _mem_source_tell
				mem64[src + at.ByteSource.tell] = tmp
				addr.near @tmp, _mem_source_size
				mem64[src + at.ByteSource.size] = tmp
				mem64[src + at.ByteSource.ctx] = ms

				res = at.Status.OK
				ret
			end

		// _mem_source_read(arg0=ms, arg1=dst, arg2=len) -> ret0=bytes_read or negative Status
		_mem_source_read:
			do
				let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
				let tmp0 @ abi.t0, tmp1 @ abi.t1, res @ abi.ret0
				let ms_s @ abi.s0, pos_s @ abi.s1, count_s @ abi.s2

				if a0 == 0 then
					res = at.Status.INVALID
					ret
				end
				if a2 == 0 then
					res = 0
					ret
				end
				if a1 == 0 then
					res = at.Status.INVALID
					ret
				end

				tmp0 = mem64[a0 + at.MemSource.pos]
				tmp1 = mem64[a0 + at.MemSource.len]
				if tmp0 >=u tmp1 then
					res = 0
					ret
				end

				tmp1 -= tmp0
				if a2 >u tmp1 then
					a2 = tmp1
				end

				frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
					ms_s = a0
					pos_s = tmp0
					count_s = a2

					tmp1 = mem64[ms_s + at.MemSource.data]
					tmp1 += pos_s
					a0 = a1
					a1 = tmp1
					a2 = count_s
					invoke _copy_bytes

					pos_s += count_s
					mem64[ms_s + at.MemSource.pos] = pos_s
					res = count_s
				end
				ret
			end

		// _mem_source_seek(arg0=ms, arg1=offset, arg2=whence) -> ret0=new_pos or negative Status
		_mem_source_seek:
			do
				let ms @ abi.arg0, off @ abi.arg1, wh @ abi.arg2
				let base @ abi.t0, total @ abi.t1, res @ abi.ret0

				if ms == 0 then
					res = at.Status.INVALID
					ret
				end

				total = mem64[ms + at.MemSource.len]
				if wh:32 == at.SeekWhence.SET then
					base = 0
				else
					if wh:32 == at.SeekWhence.CUR then
						base = mem64[ms + at.MemSource.pos]
					else
						if wh:32 == at.SeekWhence.END then
							base = total
						else
							res = at.Status.SEEK
							ret
						end
					end
				end

				if off >=s 0 then
					off += base
					if off <u base then
						res = at.Status.SEEK
						ret
					end
					if off >u total then
						res = at.Status.SEEK
						ret
					end
					base = off
				else
					wh = 0
					wh -= off
					if wh >u base then
						res = at.Status.SEEK
						ret
					end
					base -= wh
					if base >u total then
						res = at.Status.SEEK
						ret
					end
				end

				mem64[ms + at.MemSource.pos] = base
				res = base
				ret
			end

		// _mem_source_tell(arg0=ms) -> ret0=pos or INVALID
		_mem_source_tell:
			do
				let ms @ abi.arg0, res @ abi.ret0

				if ms == 0 then
					res = at.Status.INVALID
					ret
				end
				res = mem64[ms + at.MemSource.pos]
				ret
			end

		// _mem_source_size(arg0=ms) -> ret0=len or INVALID
		_mem_source_size:
			do
				let ms @ abi.arg0, res @ abi.ret0

				if ms == 0 then
					res = at.Status.INVALID
					ret
				end
				res = mem64[ms + at.MemSource.len]
				ret
			end

		// ============================================================================
		// 2. MemSink Implementation
		// ============================================================================

		// mem_sink_init(arg0=ms, arg1=sink, arg2=data, arg3=cap) -> ret0=Status
		mem_sink_init:
			do
				let ms @ abi.arg0, sink @ abi.arg1, data @ abi.arg2, cap @ abi.arg3
				let tmp @ abi.t0, res @ abi.ret0

				if ms == 0 then
					res = at.Status.INVALID
					ret
				end
				if sink == 0 then
					res = at.Status.INVALID
					ret
				end
				if cap ~= 0 then
					if data == 0 then
						res = at.Status.INVALID
						ret
					end
				end

				mem64[ms + at.MemSink.data] = data
				mem64[ms + at.MemSink.cap] = cap
				tmp = 0
				mem64[ms + at.MemSink.pos] = tmp
				mem64[ms + at.MemSink.written] = tmp

				addr.near @tmp, _mem_sink_write
				mem64[sink + at.ByteSink.write] = tmp
				addr.near @tmp, _mem_sink_seek
				mem64[sink + at.ByteSink.seek] = tmp
				addr.near @tmp, _mem_sink_tell
				mem64[sink + at.ByteSink.tell] = tmp
				addr.near @tmp, _mem_sink_flush
				mem64[sink + at.ByteSink.flush] = tmp
				mem64[sink + at.ByteSink.ctx] = ms

				res = at.Status.OK
				ret
			end

		// _mem_sink_write(arg0=ms, arg1=data, arg2=len) -> ret0=bytes_written or negative Status
		_mem_sink_write:
			do
				let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
				let tmp0 @ abi.t0, tmp1 @ abi.t1, res @ abi.ret0
				let ms_s @ abi.s0, pos_s @ abi.s1, len_s @ abi.s2

				if a0 == 0 then
					res = at.Status.INVALID
					ret
				end
				if a2 == 0 then
					res = 0
					ret
				end
				if a1 == 0 then
					res = at.Status.INVALID
					ret
				end

				tmp0 = mem64[a0 + at.MemSink.pos]
				tmp1 = mem64[a0 + at.MemSink.cap]
				if tmp0 >u tmp1 then
					res = at.Status.BUFFER
					ret
				end
				tmp1 -= tmp0
				if a2 >u tmp1 then
					res = at.Status.BUFFER
					ret
				end

				frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
					ms_s = a0
					pos_s = tmp0
					len_s = a2

					tmp1 = mem64[ms_s + at.MemSink.data]
					tmp1 += pos_s
					a0 = tmp1
					// a1 already holds data
					a2 = len_s
					invoke _copy_bytes

					pos_s += len_s
					mem64[ms_s + at.MemSink.pos] = pos_s
					tmp0 = mem64[ms_s + at.MemSink.written]
					if pos_s >u tmp0 then
						mem64[ms_s + at.MemSink.written] = pos_s
					end
					res = len_s
				end
				ret
			end

		// _mem_sink_seek(arg0=ms, arg1=offset, arg2=whence) -> ret0=new_pos or negative Status
		_mem_sink_seek:
			do
				let ms @ abi.arg0, off @ abi.arg1, wh @ abi.arg2
				let base @ abi.t0, cap @ abi.t1, res @ abi.ret0

				if ms == 0 then
					res = at.Status.INVALID
					ret
				end

				cap = mem64[ms + at.MemSink.cap]
				if wh:32 == at.SeekWhence.SET then
					base = 0
				else
					if wh:32 == at.SeekWhence.CUR then
						base = mem64[ms + at.MemSink.pos]
					else
						if wh:32 == at.SeekWhence.END then
							base = mem64[ms + at.MemSink.written]
						else
							res = at.Status.SEEK
							ret
						end
					end
				end

				if off >=s 0 then
					off += base
					if off <u base then
						res = at.Status.SEEK
						ret
					end
					if off >u cap then
						res = at.Status.SEEK
						ret
					end
					base = off
				else
					wh = 0
					wh -= off
					if wh >u base then
						res = at.Status.SEEK
						ret
					end
					base -= wh
					if base >u cap then
						res = at.Status.SEEK
						ret
					end
				end

				mem64[ms + at.MemSink.pos] = base
				res = base
				ret
			end

		// _mem_sink_tell(arg0=ms) -> ret0=pos or INVALID
		_mem_sink_tell:
			do
				let ms @ abi.arg0, res @ abi.ret0

				if ms == 0 then
					res = at.Status.INVALID
					ret
				end
				res = mem64[ms + at.MemSink.pos]
				ret
			end

		// _mem_sink_flush(arg0=ms) -> ret0=OK or INVALID
		_mem_sink_flush:
			do
				let ms @ abi.arg0, res @ abi.ret0

				if ms == 0 then
					res = at.Status.INVALID
					ret
				end
				res = at.Status.OK
				ret
			end

		// ============================================================================
		// 3. ByteRing Implementation
		// ============================================================================

		// byte_ring_init(arg0=br, arg1=src, arg2=buf, arg3=cap) -> ret0=Status
		byte_ring_init:
			do
				let br @ abi.arg0, src @ abi.arg1, buf @ abi.arg2, cap @ abi.arg3
				let tmp @ abi.t0, res @ abi.ret0

				if br == 0 then
					res = at.Status.INVALID
					ret
				end
				if buf == 0 then
					res = at.Status.INVALID
					ret
				end
				if cap == 0 then
					res = at.Status.INVALID
					ret
				end

				mem64[br + at.ByteRing.buf] = buf
				mem64[br + at.ByteRing.cap] = cap
				tmp = 0
				mem64[br + at.ByteRing.read_pos] = tmp
				mem64[br + at.ByteRing.write_pos] = tmp
				mem64[br + at.ByteRing.count] = tmp
				mem64[br + at.ByteRing.total_read] = tmp
				mem64[br + at.ByteRing.eof] = tmp

				if src ~= 0 then
					addr.near @tmp, _byte_ring_read
					mem64[src + at.ByteSource.read] = tmp
					tmp = 0
					mem64[src + at.ByteSource.seek] = tmp
					addr.near @tmp, _byte_ring_tell
					mem64[src + at.ByteSource.tell] = tmp
					tmp = 0
					mem64[src + at.ByteSource.size] = tmp
					mem64[src + at.ByteSource.ctx] = br
				end

				res = at.Status.OK
				ret
			end

		// byte_ring_push(arg0=br, arg1=data, arg2=len) -> ret0=bytes_pushed or INVALID
		byte_ring_push:
			do
				let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
				let tmp0 @ abi.t0, tmp1 @ abi.t1, res @ abi.ret0
				let br_s @ abi.s0, data_s @ abi.s1, total_s @ abi.s2, first_s @ abi.s3, wpos_s @ abi.s4

				if a0 == 0 then
					res = at.Status.INVALID
					ret
				end
				if a2 ~= 0 then
					if a1 == 0 then
						res = at.Status.INVALID
						ret
					end
				end
				tmp0:32 = mem32[a0 + at.ByteRing.eof]
				if tmp0:32 ~= 0 then
					res = at.Status.INVALID
					ret
				end
				if a2 == 0 then
					res = 0
					ret
				end

				tmp0 = mem64[a0 + at.ByteRing.cap]
				tmp1 = mem64[a0 + at.ByteRing.count]
				if tmp1 >=u tmp0 then
					res = 0
					ret
				end
				tmp0 -= tmp1
				if a2 >u tmp0 then
					a2 = tmp0
				end

				frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
					br_s = a0
					data_s = a1
					total_s = a2

					wpos_s = mem64[br_s + at.ByteRing.write_pos]
					tmp0 = mem64[br_s + at.ByteRing.cap]
					first_s = tmp0
					first_s -= wpos_s
					if first_s >u total_s then
						first_s = total_s
					end

					a0 = mem64[br_s + at.ByteRing.buf]
					a0 += wpos_s
					a1 = data_s
					a2 = first_s
					invoke _copy_bytes

					tmp1 = total_s
					tmp1 -= first_s
					if tmp1 >u 0 then
						a0 = mem64[br_s + at.ByteRing.buf]
						a1 = data_s
						a1 += first_s
						a2 = tmp1
						wpos_s = tmp1
						invoke _copy_bytes
					else
						wpos_s += first_s
						tmp0 = mem64[br_s + at.ByteRing.cap]
						if wpos_s == tmp0 then
							wpos_s = 0
						end
					end

					mem64[br_s + at.ByteRing.write_pos] = wpos_s
					tmp0 = mem64[br_s + at.ByteRing.count]
					tmp0 += total_s
					mem64[br_s + at.ByteRing.count] = tmp0
					res = total_s
				end
				ret
			end

		// byte_ring_finish(arg0=br)
		byte_ring_finish:
			do
				let br @ abi.arg0, tmp @ abi.t0

				if br == 0 then
					ret
				end
				tmp:32 = 1
				mem32[br + at.ByteRing.eof] = tmp:32
				ret
			end

		// byte_ring_available(arg0=br) -> ret0=count
		byte_ring_available:
			do
				let br @ abi.arg0, res @ abi.ret0

				if br == 0 then
					res = 0
					ret
				end
				res = mem64[br + at.ByteRing.count]
				ret
			end

		// byte_ring_space(arg0=br) -> ret0=cap-count
		byte_ring_space:
			do
				let br @ abi.arg0, tmp @ abi.t0, res @ abi.ret0

				if br == 0 then
					res = 0
					ret
				end
				tmp = mem64[br + at.ByteRing.count]
				res = mem64[br + at.ByteRing.cap]
				if tmp >=u res then
					res = 0
					ret
				end
				res -= tmp
				ret
			end

		// byte_ring_reset(arg0=br)
		byte_ring_reset:
			do
				let br @ abi.arg0, zero @ abi.t0

				if br == 0 then
					ret
				end
				zero = 0
				mem64[br + at.ByteRing.read_pos] = zero
				mem64[br + at.ByteRing.write_pos] = zero
				mem64[br + at.ByteRing.count] = zero
				mem64[br + at.ByteRing.total_read] = zero
				mem64[br + at.ByteRing.eof] = zero
				ret
			end

		// _byte_ring_read(arg0=br, arg1=dst, arg2=len) -> ret0=bytes_read, 0 (EOF), or NEED_MORE
		_byte_ring_read:
			do
				let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
				let tmp0 @ abi.t0, tmp1 @ abi.t1, res @ abi.ret0
				let br_s @ abi.s0, dst_s @ abi.s1, total_s @ abi.s2, first_s @ abi.s3, rpos_s @ abi.s4

				if a0 == 0 then
					res = at.Status.INVALID
					ret
				end
				if a2 == 0 then
					res = 0
					ret
				end
				if a1 == 0 then
					res = at.Status.INVALID
					ret
				end

				tmp0 = mem64[a0 + at.ByteRing.count]
				if tmp0 == 0 then
					tmp1:32 = mem32[a0 + at.ByteRing.eof]
					if tmp1:32 ~= 0 then
						res = 0
					else
						res = at.Status.NEED_MORE
					end
					ret
				end

				if a2 >u tmp0 then
					a2 = tmp0
				end

				frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
					br_s = a0
					dst_s = a1
					total_s = a2

					rpos_s = mem64[br_s + at.ByteRing.read_pos]
					tmp0 = mem64[br_s + at.ByteRing.cap]
					first_s = tmp0
					first_s -= rpos_s
					if first_s >u total_s then
						first_s = total_s
					end

					a0 = dst_s
					a1 = mem64[br_s + at.ByteRing.buf]
					a1 += rpos_s
					a2 = first_s
					invoke _copy_bytes

					tmp1 = total_s
					tmp1 -= first_s
					if tmp1 >u 0 then
						a0 = dst_s
						a0 += first_s
						a1 = mem64[br_s + at.ByteRing.buf]
						a2 = tmp1
						rpos_s = tmp1
						invoke _copy_bytes
					else
						rpos_s += first_s
						tmp0 = mem64[br_s + at.ByteRing.cap]
						if rpos_s == tmp0 then
							rpos_s = 0
						end
					end

					mem64[br_s + at.ByteRing.read_pos] = rpos_s
					tmp0 = mem64[br_s + at.ByteRing.count]
					tmp0 -= total_s
					mem64[br_s + at.ByteRing.count] = tmp0
					tmp1 = mem64[br_s + at.ByteRing.total_read]
					tmp1 += total_s
					mem64[br_s + at.ByteRing.total_read] = tmp1
					res = total_s
				end
				ret
			end

		// _byte_ring_tell(arg0=br) -> ret0=total_read or INVALID
		_byte_ring_tell:
			do
				let br @ abi.arg0, res @ abi.ret0

				if br == 0 then
					res = at.Status.INVALID
					ret
				end
				res = mem64[br + at.ByteRing.total_read]
				ret
			end

		// ============================================================================
		// 4. ByteSource / ByteSink Convenience Helpers
		// ============================================================================

		// source_read(arg0=src, arg1=dst, arg2=len) -> ret0=isize
		source_read:
			do
				let a0 @ abi.arg0, fn_p @ abi.t0, res @ abi.ret0

				if a0 == 0 then
					res = at.Status.INVALID
					ret
				end
				fn_p = mem64[a0 + at.ByteSource.read]
				if fn_p == 0 then
					res = at.Status.UNSUPPORTED
					ret
				end

				frame save abi.lr, align 16
					a0 = mem64[a0 + at.ByteSource.ctx]
					invoke_ind @fn_p // advise:contract cb_io_3
				end
				ret
			end

		// source_read_exact(arg0=src, arg1=dst, arg2=len) -> ret0=Status
		source_read_exact:
			do
				let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
				let fn_p @ abi.t0, res @ abi.ret0
				let src_s @ abi.s0, dst_s @ abi.s1, rem_s @ abi.s2, fn_s @ abi.s3

				if a0 == 0 then
					res = at.Status.INVALID
					ret
				end
				if a2 == 0 then
					res = at.Status.OK
					ret
				end
				if a1 == 0 then
					res = at.Status.INVALID
					ret
				end
				fn_p = mem64[a0 + at.ByteSource.read]
				if fn_p == 0 then
					res = at.Status.UNSUPPORTED
					ret
				end

				frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, align 16
					src_s = a0
					dst_s = a1
					rem_s = a2
					fn_s = fn_p

					while rem_s >u 0 do
						a0 = mem64[src_s + at.ByteSource.ctx]
						a1 = dst_s
						a2 = rem_s
						fn_p = fn_s
						invoke_ind @fn_p // advise:contract cb_io_3
						if res <s 0 then
							goto .done
						end
						if res == 0 then
							res = at.Status.EOF
							goto .done
						end
						if res >u rem_s then
							res = rem_s
						end
						dst_s += res
						rem_s -= res
					end
					res = at.Status.OK
					.done:
				end
				ret
			end

		// source_skip(arg0=src, arg1=nbytes) -> ret0=Status
		source_skip:
			do
				let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
				let fn_p @ abi.t0, tmp @ abi.t1, res @ abi.ret0
				let src_s @ abi.s0, rem_s @ abi.s1, fn_s @ abi.s2, scratch_s @ abi.s3

				if a0 == 0 then
					res = at.Status.INVALID
					ret
				end
				if a1 == 0 then
					res = at.Status.OK
					ret
				end

				frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, locals(scratch: u8[64]), align 16
					src_s = a0
					rem_s = a1

					fn_p = mem64[src_s + at.ByteSource.seek]
					if fn_p ~= 0 then
						if rem_s >=s 0 then
							a0 = mem64[src_s + at.ByteSource.ctx]
							a1 = rem_s
							a2 = at.SeekWhence.CUR
							invoke_ind @fn_p // advise:contract cb_io_3
							if res >=s 0 then
								res = at.Status.OK
								goto .done
							end
							tmp = at.Status.UNSUPPORTED
							if res ~= tmp then
								goto .done
							end
						end
					end

					fn_s = mem64[src_s + at.ByteSource.read]
					if fn_s == 0 then
						res = at.Status.UNSUPPORTED
						goto .done
					end
					addr_stack @scratch_s, frame.scratch

					while rem_s >u 0 do
						tmp = rem_s
						if tmp >u 64 then
							tmp = 64
						end
						a0 = mem64[src_s + at.ByteSource.ctx]
						a1 = scratch_s
						a2 = tmp
						fn_p = fn_s
						invoke_ind @fn_p // advise:contract cb_io_3
						if res <s 0 then
							goto .done
						end
						if res == 0 then
							res = at.Status.EOF
							goto .done
						end
						if res >u rem_s then
							res = rem_s
						end
						rem_s -= res
					end
					res = at.Status.OK
					.done:
				end
				ret
			end

		// source_seek(arg0=src, arg1=offset, arg2=whence) -> ret0=i64
		source_seek:
			do
				let a0 @ abi.arg0, fn_p @ abi.t0, res @ abi.ret0

				if a0 == 0 then
					res = at.Status.INVALID
					ret
				end
				fn_p = mem64[a0 + at.ByteSource.seek]
				if fn_p == 0 then
					res = at.Status.UNSUPPORTED
					ret
				end

				frame save abi.lr, align 16
					a0 = mem64[a0 + at.ByteSource.ctx]
					invoke_ind @fn_p // advise:contract cb_io_3
				end
				ret
			end

		// source_tell(arg0=src) -> ret0=i64
		source_tell:
			do
				let a0 @ abi.arg0, fn_p @ abi.t0, res @ abi.ret0

				if a0 == 0 then
					res = at.Status.INVALID
					ret
				end
				fn_p = mem64[a0 + at.ByteSource.tell]
				if fn_p == 0 then
					res = at.Status.UNSUPPORTED
					ret
				end

				frame save abi.lr, align 16
					a0 = mem64[a0 + at.ByteSource.ctx]
					invoke_ind @fn_p // advise:contract cb_io_1
				end
				ret
			end

		// source_size(arg0=src) -> ret0=i64
		source_size:
			do
				let a0 @ abi.arg0, fn_p @ abi.t0, res @ abi.ret0

				if a0 == 0 then
					res = at.Status.INVALID
					ret
				end
				fn_p = mem64[a0 + at.ByteSource.size]
				if fn_p == 0 then
					res = at.Status.UNSUPPORTED
					ret
				end

				frame save abi.lr, align 16
					a0 = mem64[a0 + at.ByteSource.ctx]
					invoke_ind @fn_p // advise:contract cb_io_1
				end
				ret
			end

		// sink_write_all(arg0=sink, arg1=data, arg2=len) -> ret0=Status
		sink_write_all:
			do
				let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
				let fn_p @ abi.t0, res @ abi.ret0
				let sink_s @ abi.s0, data_s @ abi.s1, rem_s @ abi.s2, fn_s @ abi.s3

				if a0 == 0 then
					res = at.Status.INVALID
					ret
				end
				if a2 == 0 then
					res = at.Status.OK
					ret
				end
				if a1 == 0 then
					res = at.Status.INVALID
					ret
				end
				fn_p = mem64[a0 + at.ByteSink.write]
				if fn_p == 0 then
					res = at.Status.UNSUPPORTED
					ret
				end

				frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, align 16
					sink_s = a0
					data_s = a1
					rem_s = a2
					fn_s = fn_p

					while rem_s >u 0 do
						a0 = mem64[sink_s + at.ByteSink.ctx]
						a1 = data_s
						a2 = rem_s
						fn_p = fn_s
						invoke_ind @fn_p // advise:contract cb_io_3
						if res <s 0 then
							goto .done
						end
						if res == 0 then
							res = at.Status.IO
							goto .done
						end
						if res >u rem_s then
							res = rem_s
						end
						data_s += res
						rem_s -= res
					end
					res = at.Status.OK
					.done:
				end
				ret
			end

		// sink_seek(arg0=sink, arg1=offset, arg2=whence) -> ret0=i64
		sink_seek:
			do
				let a0 @ abi.arg0, fn_p @ abi.t0, res @ abi.ret0

				if a0 == 0 then
					res = at.Status.INVALID
					ret
				end
				fn_p = mem64[a0 + at.ByteSink.seek]
				if fn_p == 0 then
					res = at.Status.UNSUPPORTED
					ret
				end

				frame save abi.lr, align 16
					a0 = mem64[a0 + at.ByteSink.ctx]
					invoke_ind @fn_p // advise:contract cb_io_3
				end
				ret
			end

		// sink_tell(arg0=sink) -> ret0=i64
		sink_tell:
			do
				let a0 @ abi.arg0, fn_p @ abi.t0, res @ abi.ret0

				if a0 == 0 then
					res = at.Status.INVALID
					ret
				end
				fn_p = mem64[a0 + at.ByteSink.tell]
				if fn_p == 0 then
					res = at.Status.UNSUPPORTED
					ret
				end

				frame save abi.lr, align 16
					a0 = mem64[a0 + at.ByteSink.ctx]
					invoke_ind @fn_p // advise:contract cb_io_1
				end
				ret
			end

		// ============================================================================
		// 5. Lock-Free SPSC PcmRing Implementation
		// ============================================================================

		// pcm_ring_init(arg0=ring, arg1=buf, arg2=cap_frames_pow2, arg3=fmt) -> ret0=Status
		pcm_ring_init:
			do
				let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
				let lo @ abi.ret0, hi @ abi.ret1
				let tmp0 @ abi.t0, tmp1 @ abi.t1
				let ring_s @ abi.s0, buf_s @ abi.s1, cap_s @ abi.s2, fmt_s @ abi.s3

				if a0 == 0 then
					lo = at.Status.INVALID
					ret
				end
				if a1 == 0 then
					lo = at.Status.INVALID
					ret
				end
				if a3 == 0 then
					lo = at.Status.INVALID
					ret
				end
				if a2 <u 2 then
					lo = at.Status.INVALID
					ret
				end
				tmp0 = a2
				tmp0 -= 1
				tmp0 &= a2
				if tmp0 ~= 0 then
					lo = at.Status.INVALID
					ret
				end
				tmp1:32 = mem32[a3 + at.AudioFormat.frame_bytes]
				if tmp1:32 == 0 then
					lo = at.Status.INVALID
					ret
				end

				frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, align 16
					ring_s = a0
					buf_s = a1
					cap_s = a2
					fmt_s = a3

					// Checked 64x64 -> 128-bit multiply: total = cap_frames_pow2 * frame_bytes
					tmp0 = cap_s
					tmp1:32 = mem32[fmt_s + at.AudioFormat.frame_bytes]
					if_arch aarch64
						mul @lo, @tmp0, @tmp1
						umulh @hi, @tmp0, @tmp1
					elseif_arch x86_64
						mov @lo, @tmp0
						mul @tmp1
					end

					if hi ~= 0 then
						lo = at.Status.OVERFLOW
					else
						// Address wrap check: buf + total >=u buf
						tmp0 = buf_s
						tmp0 += lo
						if tmp0 <u buf_s then
							lo = at.Status.OVERFLOW
						else
							mem64[ring_s + at.PcmRing.buf] = buf_s
							mem64[ring_s + at.PcmRing.cap_frames] = cap_s
							tmp0 = cap_s
							tmp0 -= 1
							mem64[ring_s + at.PcmRing.mask] = tmp0

							tmp0:32 = mem32[fmt_s + at.AudioFormat.frame_bytes]
							mem32[ring_s + at.PcmRing.frame_bytes] = tmp0:32
							tmp0:32 = mem32[fmt_s + at.AudioFormat.channels]
							mem32[ring_s + at.PcmRing.channels] = tmp0:32
							tmp0:32 = mem32[fmt_s + at.AudioFormat.sample_rate]
							mem32[ring_s + at.PcmRing.sample_rate] = tmp0:32
							tmp0:32 = mem32[fmt_s + at.AudioFormat.format]
							mem32[ring_s + at.PcmRing.format] = tmp0:32

							tmp0 = 0
							mem64[ring_s + at.PcmRing.underruns] = tmp0
							mem64[ring_s + at.PcmRing.overruns] = tmp0

							a0 = ring_s
							a1 = 0
							invoke atom.store_release_u64

							a0 = ring_s
							a0 += at.PcmRing.write_idx
							a1 = 0
							invoke atom.store_release_u64

							lo = at.Status.OK
						end
					end
				end
				ret
			end

		// pcm_ring_available(arg0=ring) -> ret0=u64
		pcm_ring_available:
			do
				let a0 @ abi.arg0, res @ abi.ret0
				let ring_s @ abi.s0, ridx_s @ abi.s1

				if a0 == 0 then
					res = 0
					ret
				end

				frame save abi.lr, abi.s0, abi.s1, align 16
					ring_s = a0

					// Load read_idx first, then write_idx (acquire)
					a0 = ring_s
					invoke atom.load_acquire_u64
					ridx_s = res

					a0 = ring_s
					a0 += at.PcmRing.write_idx
					invoke atom.load_acquire_u64

					res -= ridx_s
				end
				ret
			end

		// pcm_ring_writable(arg0=ring) -> ret0=u64
		pcm_ring_writable:
			do
				let a0 @ abi.arg0, tmp @ abi.t0, res @ abi.ret0
				let ring_s @ abi.s0

				if a0 == 0 then
					res = 0
					ret
				end

				frame save abi.lr, abi.s0, align 16
					ring_s = a0
					invoke pcm_ring_available
					tmp = mem64[ring_s + at.PcmRing.cap_frames]
					if res >=u tmp then
						res = 0
					else
						tmp -= res
						res = tmp
					end
				end
				ret
			end

		// pcm_ring_write(arg0=ring, arg1=src, arg2=frames) -> ret0=u32 written
		pcm_ring_write:
			do
				let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
				let tmp0 @ abi.t0, tmp1 @ abi.t1, res @ abi.ret0
				let ring_s @ abi.s0, src_s @ abi.s1, widx_s @ abi.s2, count_s @ abi.s3, first_s @ abi.s4

				if a0 == 0 then
					res = 0
					ret
				end
				a2:32 = a2:32
				if a2 == 0 then
					res = 0
					ret
				end
				if a1 == 0 then
					res = 0
					ret
				end

				frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
					ring_s = a0
					src_s = a1
					count_s = a2

					a0 = ring_s
					a0 += at.PcmRing.write_idx
					invoke atom.load_acquire_u64
					widx_s = res

					a0 = ring_s
					invoke atom.load_acquire_u64

					// used = widx - ridx; writable = cap - used
					tmp0 = widx_s
					tmp0 -= res
					tmp1 = mem64[ring_s + at.PcmRing.cap_frames]
					if tmp0 >=u tmp1 then
						tmp1 = 0
					else
						tmp1 -= tmp0
					end

					if tmp1 <u count_s then
						tmp0 = mem64[ring_s + at.PcmRing.overruns]
						tmp0 += 1
						mem64[ring_s + at.PcmRing.overruns] = tmp0
						count_s = tmp1
					end

					if count_s == 0 then
						res = 0
						goto .done
					end

					// pos = widx & mask; first = min(count, cap - pos)
					tmp0 = mem64[ring_s + at.PcmRing.mask]
					tmp0 &= widx_s
					tmp1 = mem64[ring_s + at.PcmRing.cap_frames]
					first_s = tmp1
					first_s -= tmp0
					if first_s >u count_s then
						first_s = count_s
					end

					// Span 0 copy: dst = buf + pos * frame_bytes, len = first * frame_bytes
					tmp1:32 = mem32[ring_s + at.PcmRing.frame_bytes]
					tmp0 *= tmp1
					a0 = mem64[ring_s + at.PcmRing.buf]
					a0 += tmp0
					a1 = src_s
					a2 = first_s
					a2 *= tmp1
					invoke _copy_bytes

					// Span 1 wraparound copy if second = count - first > 0
					tmp0 = count_s
					tmp0 -= first_s
					if tmp0 >u 0 then
						tmp1:32 = mem32[ring_s + at.PcmRing.frame_bytes]
						a0 = mem64[ring_s + at.PcmRing.buf]
						a1 = first_s
						a1 *= tmp1
						a1 += src_s
						a2 = tmp0
						a2 *= tmp1
						invoke _copy_bytes
					end

					// Publish write_idx + count with release semantics
					a0 = ring_s
					a0 += at.PcmRing.write_idx
					a1 = widx_s
					a1 += count_s
					invoke atom.store_release_u64

					res:32 = count_s:32
					.done:
				end
				ret
			end

		// pcm_ring_read(arg0=ring, arg1=dst, arg2=max_frames) -> ret0=u32 read
		pcm_ring_read:
			do
				let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
				let tmp0 @ abi.t0, tmp1 @ abi.t1, res @ abi.ret0
				let ring_s @ abi.s0, dst_s @ abi.s1, ridx_s @ abi.s2, count_s @ abi.s3, first_s @ abi.s4

				if a0 == 0 then
					res = 0
					ret
				end
				a2:32 = a2:32
				if a2 == 0 then
					res = 0
					ret
				end
				if a1 == 0 then
					res = 0
					ret
				end

				frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
					ring_s = a0
					dst_s = a1
					count_s = a2

					a0 = ring_s
					invoke atom.load_acquire_u64
					ridx_s = res

					a0 = ring_s
					a0 += at.PcmRing.write_idx
					invoke atom.load_acquire_u64

					// avail = widx - ridx
					tmp1 = res
					tmp1 -= ridx_s
					if tmp1 <u count_s then
						tmp0 = mem64[ring_s + at.PcmRing.underruns]
						tmp0 += 1
						mem64[ring_s + at.PcmRing.underruns] = tmp0
						count_s = tmp1
					end

					if count_s == 0 then
						res = 0
						goto .done
					end

					// pos = ridx & mask; first = min(count, cap - pos)
					tmp0 = mem64[ring_s + at.PcmRing.mask]
					tmp0 &= ridx_s
					tmp1 = mem64[ring_s + at.PcmRing.cap_frames]
					first_s = tmp1
					first_s -= tmp0
					if first_s >u count_s then
						first_s = count_s
					end

					// Span 0 copy: src = buf + pos * frame_bytes, len = first * frame_bytes
					tmp1:32 = mem32[ring_s + at.PcmRing.frame_bytes]
					tmp0 *= tmp1
					a0 = dst_s
					a1 = mem64[ring_s + at.PcmRing.buf]
					a1 += tmp0
					a2 = first_s
					a2 *= tmp1
					invoke _copy_bytes

					// Span 1 wraparound copy if second = count - first > 0
					tmp0 = count_s
					tmp0 -= first_s
					if tmp0 >u 0 then
						tmp1:32 = mem32[ring_s + at.PcmRing.frame_bytes]
						a0 = first_s
						a0 *= tmp1
						a0 += dst_s
						a1 = mem64[ring_s + at.PcmRing.buf]
						a2 = tmp0
						a2 *= tmp1
						invoke _copy_bytes
					end

					// Publish read_idx + count with release semantics
					a0 = ring_s
					a1 = ridx_s
					a1 += count_s
					invoke atom.store_release_u64

					res:32 = count_s:32
					.done:
				end
				ret
			end

		// pcm_ring_acquire_write(arg0=ring, arg1=max_frames, arg2=out_span) -> ret0=u32 total_frames
		pcm_ring_acquire_write:
			do
				let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
				let tmp0 @ abi.t0, tmp1 @ abi.t1, res @ abi.ret0
				let ring_s @ abi.s0, max_s @ abi.s1, span_s @ abi.s2, widx_s @ abi.s3

				if a2 == 0 then
					res = 0
					ret
				end
				tmp0 = 0
				mem64[a2 + at.RingSpan.ptr0] = tmp0
				mem64[a2 + at.RingSpan.ptr1] = tmp0
				mem64[a2 + at.RingSpan.frames0] = tmp0

				if a0 == 0 then
					res = 0
					ret
				end
				a1:32 = a1:32
				if a1 == 0 then
					res = 0
					ret
				end

				frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, align 16
					ring_s = a0
					max_s = a1
					span_s = a2

					a0 = ring_s
					a0 += at.PcmRing.write_idx
					invoke atom.load_acquire_u64
					widx_s = res

					a0 = ring_s
					invoke atom.load_acquire_u64

					tmp0 = widx_s
					tmp0 -= res
					tmp1 = mem64[ring_s + at.PcmRing.cap_frames]
					if tmp0 >=u tmp1 then
						res = 0
						goto .done
					end
					tmp1 -= tmp0
					if max_s >u tmp1 then
						max_s = tmp1
					end
					if max_s == 0 then
						res = 0
						goto .done
					end

					// pos = widx & mask; first = min(max_s, cap - pos)
					tmp0 = mem64[ring_s + at.PcmRing.mask]
					tmp0 &= widx_s
					tmp1 = mem64[ring_s + at.PcmRing.cap_frames]
					tmp1 -= tmp0
					if tmp1 >u max_s then
						tmp1 = max_s
					end

					// ptr0 = buf + pos * frame_bytes; frames0 = first
					a1:32 = mem32[ring_s + at.PcmRing.frame_bytes]
					tmp0 *= a1
					a0 = mem64[ring_s + at.PcmRing.buf]
					tmp0 += a0
					mem64[span_s + at.RingSpan.ptr0] = tmp0
					mem32[span_s + at.RingSpan.frames0] = tmp1:32

					// second = max_s - first
					tmp0 = max_s
					tmp0 -= tmp1
					if tmp0 >u 0 then
						mem64[span_s + at.RingSpan.ptr1] = a0
						mem32[span_s + at.RingSpan.frames1] = tmp0:32
					end

					res:32 = max_s:32
					.done:
				end
				ret
			end

		// pcm_ring_commit_write(arg0=ring, arg1=frames)
		pcm_ring_commit_write:
			do
				let a0 @ abi.arg0, a1 @ abi.arg1, tmp0 @ abi.t0, res @ abi.ret0
				let ring_s @ abi.s0, frames_s @ abi.s1, widx_s @ abi.s2

				if a0 == 0 then
					ret
				end
				a1:32 = a1:32
				if a1 == 0 then
					ret
				end

				frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
					ring_s = a0
					frames_s = a1

					a0 = ring_s
					a0 += at.PcmRing.write_idx
					invoke atom.load_acquire_u64
					widx_s = res

					a0 = ring_s
					invoke atom.load_acquire_u64
					// writable = cap_frames - (widx - ridx)
					tmp0 = widx_s
					tmp0 -= res
					a0 = mem64[ring_s + at.PcmRing.cap_frames]
					if tmp0 >=u a0 then
						frames_s = 0
					else
						a0 -= tmp0
						if frames_s >u a0 then
							frames_s = a0
						end
					end

					if frames_s >u 0 then
						a1 = widx_s
						a1 += frames_s
						a0 = ring_s
						a0 += at.PcmRing.write_idx
						invoke atom.store_release_u64
					end
				end
				ret
			end

		// pcm_ring_acquire_read(arg0=ring, arg1=max_frames, arg2=out_span) -> ret0=u32 total_frames
		pcm_ring_acquire_read:
			do
				let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
				let tmp0 @ abi.t0, tmp1 @ abi.t1, res @ abi.ret0
				let ring_s @ abi.s0, max_s @ abi.s1, span_s @ abi.s2, ridx_s @ abi.s3

				if a2 == 0 then
					res = 0
					ret
				end
				tmp0 = 0
				mem64[a2 + at.RingSpan.ptr0] = tmp0
				mem64[a2 + at.RingSpan.ptr1] = tmp0
				mem64[a2 + at.RingSpan.frames0] = tmp0

				if a0 == 0 then
					res = 0
					ret
				end
				a1:32 = a1:32
				if a1 == 0 then
					res = 0
					ret
				end

				frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, align 16
					ring_s = a0
					max_s = a1
					span_s = a2

					a0 = ring_s
					invoke atom.load_acquire_u64
					ridx_s = res

					a0 = ring_s
					a0 += at.PcmRing.write_idx
					invoke atom.load_acquire_u64

					tmp1 = res
					tmp1 -= ridx_s
					if max_s >u tmp1 then
						max_s = tmp1
					end
					if max_s == 0 then
						res = 0
						goto .done
					end

					// pos = ridx & mask; first = min(max_s, cap - pos)
					tmp0 = mem64[ring_s + at.PcmRing.mask]
					tmp0 &= ridx_s
					tmp1 = mem64[ring_s + at.PcmRing.cap_frames]
					tmp1 -= tmp0
					if tmp1 >u max_s then
						tmp1 = max_s
					end

					// ptr0 = buf + pos * frame_bytes; frames0 = first
					a1:32 = mem32[ring_s + at.PcmRing.frame_bytes]
					tmp0 *= a1
					a0 = mem64[ring_s + at.PcmRing.buf]
					tmp0 += a0
					mem64[span_s + at.RingSpan.ptr0] = tmp0
					mem32[span_s + at.RingSpan.frames0] = tmp1:32

					// second = max_s - first
					tmp0 = max_s
					tmp0 -= tmp1
					if tmp0 >u 0 then
						mem64[span_s + at.RingSpan.ptr1] = a0
						mem32[span_s + at.RingSpan.frames1] = tmp0:32
					end

					res:32 = max_s:32
					.done:
				end
				ret
			end

		// pcm_ring_commit_read(arg0=ring, arg1=frames)
		pcm_ring_commit_read:
			do
				let a0 @ abi.arg0, a1 @ abi.arg1, tmp0 @ abi.t0, res @ abi.ret0
				let ring_s @ abi.s0, frames_s @ abi.s1, ridx_s @ abi.s2

				if a0 == 0 then
					ret
				end
				a1:32 = a1:32
				if a1 == 0 then
					ret
				end

				frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
					ring_s = a0
					frames_s = a1

					a0 = ring_s
					invoke atom.load_acquire_u64
					ridx_s = res

					a0 = ring_s
					a0 += at.PcmRing.write_idx
					invoke atom.load_acquire_u64
					// available = widx - ridx
					tmp0 = res
					tmp0 -= ridx_s
					if frames_s >u tmp0 then
						frames_s = tmp0
					end

					if frames_s >u 0 then
						a1 = ridx_s
						a1 += frames_s
						a0 = ring_s
						invoke atom.store_release_u64
					end
				end
				ret
			end

		// pcm_ring_reset(arg0=ring)
		pcm_ring_reset:
			do
				let a0 @ abi.arg0, a1 @ abi.arg1, zero @ abi.t0
				let ring_s @ abi.s0

				if a0 == 0 then
					ret
				end

				frame save abi.lr, abi.s0, align 16
					ring_s = a0
					zero = 0
					mem64[ring_s + at.PcmRing.underruns] = zero
					mem64[ring_s + at.PcmRing.overruns] = zero

					a0 = ring_s
					a1 = 0
					invoke atom.store_release_u64

					a0 = ring_s
					a0 += at.PcmRing.write_idx
					a1 = 0
					invoke atom.store_release_u64
				end
				ret
			end

		end
