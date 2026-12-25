// std/os/async_file.asm — Layer 2: Cross-OS Asynchronous Whole-File Read / Write / Copy Jobs
// Targets: `sysv_x64`, `aapcs64`, `darwin_a64`, `darwin_x64`, `win64_x64`, `win64_a64`.
// Dependencies: std/atomic.asm and std/os/{fs,thread,sync,vm,time}.asm (portable façades).
// Emits 0 bytes on import, zero hidden mutable globals, pin-safe (r15 / x28), zero SIMD.
// Caller emits `async_file.all_text` (plus `async_file.pe_iat`/`pe_idt`/`pe_rdata` on Win64),
// or emits `async_file.text` plus the dependencies' text/PE regions explicitly.
//
// Ownership & abandonment contract:
//   - `read_start` / `write_start` / `copy_start` copy every caller path and payload into
//     operation-owned page mappings BEFORE returning. Caller path/payload buffers may be
//     mutated or freed immediately after a successful start.
//   - The worker thread only ever dereferences the internal operation mapping; it never
//     touches the caller's AsyncFileJob, path buffers, payload buffers, or caller stack.
//   - `release` while a job is running marks the operation abandoned and returns immediately.
//     The caller may free/release its AsyncFileJob memory immediately afterwards. When the
//     stuck disk eventually answers, the worker closes its file handle(s), frees all
//     operation-owned path/payload/result mappings, and on Linux blocks signals, clears
//     clear_child_tid via set_tid_address(NULL), switches to the operation mapping as a
//     temporary stack to unmap its own thread stack and operation page, and exits (Win64
//     closes its own thread handle and frees the operation page; macOS calls the validated
//     pthread_detach callback copied into the operation before freeing it).
//   - `release` after completion joins the worker, frees all owned mappings, and clears the job.
//     If the join fails, release returns the join error and retains the live operation mapping,
//     ownership, and handles so the caller can retry; it never frees on a failed join.
//   - Caller-side handle methods are single-owner / sole-caller serialized: do not call
//     start/poll/wait/release concurrently on the same AsyncFileJob. Distinct jobs may run
//     concurrently. Startup cost per job is one page mapping, path/payload copies, a 64 KiB
//     stack mapping + thread on Linux (OS stack on Win64, pthread on Darwin), and for copy an
//     exclusive sibling temp file + atomic rename on success.
//   - Copy never truncates the destination directly: it writes an exclusive sibling scratch
//     file and atomically replaces the destination only after all data is written and the
//     delayed close succeeds. Same-file, hardlink, and symlink destinations therefore preserve
//     the source contents.
//   - Windows I/O requests are chunked to <= 1 GiB (a sane DWORD count) for >4 GiB payloads.
//   - Darwin has no synchronous fallback: job.thr_procs must point to a valid
//     AsyncFileDarwinProcs (pthread_create/join/detach) copied into the operation before spawn;
//     missing/invalid callbacks fail start with ERR_SPAWN.
//
// Uniform Cross-OS API (all 6 targets, <= 4 GP args):
//   init(job: *AsyncFileJob)
//   read_start(job: *AsyncFileJob, path: *const u8, max_bytes: usize) -> i64
//   write_start(job: *AsyncFileJob, path: *const u8, src: *const u8, len: usize) -> i64
//   copy_start(job: *AsyncFileJob, src_path: *const u8, dst_path: *const u8) -> i64
//   poll(job: *AsyncFileJob) -> i64            (0=running, 1=done, <0 invalid)
//   wait(job: *AsyncFileJob, timeout_ns: u64) -> i64 (1=done, 0=timeout, <0 invalid)
//   release(job: *AsyncFileJob) -> i64         (0=released/abandoned, <0 invalid)
//   abandon(job: *AsyncFileJob) -> i64         (alias of release; explicitly safe while stuck)
//   start_read/start_write/start_copy          (aliases of *_start)
//
// Result fields in AsyncFileJob after poll/wait reports done:
//   result   = bytes read/written/copied (>=0) or negative error
//   data     = operation-owned read result buffer (valid only for kind==READ && result>=0)
//   length   = valid bytes in data (read) or result byte count (read/write/copy)
//   capacity = allocated capacity of data (page-rounded)
//   For write/copy, data == 0 and result is the byte count (or negative error).
//   release invalidates data/length/capacity and frees the result mapping.

module_version 1, 0, 0

import "std/atomic.asm" as atom
import "std/os/fs.asm" as osfs
import "std/os/thread.asm" as thr
import "std/os/sync.asm" as sync
import "std/os/vm.asm" as vm
import "std/os/time.asm" as tm

if_abi linux
	import "../abi/linux.asm" as sys
	if_arch x86_64
		_SYS_SET_TID_ADDRESS = 218
	elseif_arch aarch64
		_SYS_SET_TID_ADDRESS = 96
	end
elseif_abi win64
	import "../abi/win32.asm" as w32
end

// ---- Job Kinds & States ----
KIND_NONE  = 0 // advise:ignore enum-opportunity
KIND_READ  = 1
KIND_WRITE = 2
KIND_COPY  = 3

STATE_IDLE    = 0
STATE_RUNNING = 1
STATE_DONE    = 2

// Portable error codes (I/O errors from std/os/fs may also be negative OS errno)
ERR_INVALID = -1000
ERR_NOMEM   = -1001
ERR_SPAWN   = -1002
ERR_BUSY    = -1003
ERR_NOSPACE = -1004
ERR_IO      = -1005
ERR_EXISTS  = -1006

// Linux/Darwin EINTR is -4; Windows fs returns -1 for all I/O failures.
_EINTR = -4

PAGE_BYTES         = 4096
OP_MAP_BYTES       = 4096
STACK_BYTES        = 65536
COPY_BUF_BYTES     = 65536
INITIAL_READ_BYTES = 65536
WAIT_FOREVER       = 0xffffffffffffffff
IO_CHUNK_MAX       = 0x40000000
TMP_SUFFIX_LEN     = 7
TMP_TAIL_LEN       = 23
TMP_EXTRA          = 24
_NEEXIST           = -17

// ---- Optional Darwin pthread callback table (24 bytes; caller-owned, copied into op) ----
// First two fields match std/os/thread_darwin.asm's 16-byte DarwinThreadProcs layout.
struct AsyncFileDarwinProcs, layout=c
	pthread_create: u64 // +0  int pthread_create(pthread_t*, const attr*, fn, arg)
	pthread_join:   u64 // +8  int pthread_join(pthread_t, void**)
	pthread_detach: u64 // +16 int pthread_detach(pthread_t)
end
assert AsyncFileDarwinProcs.SIZE == 24
assert AsyncFileDarwinProcs.ALIGN == 8
assert AsyncFileDarwinProcs.pthread_create == 0
assert AsyncFileDarwinProcs.pthread_join == 8
assert AsyncFileDarwinProcs.pthread_detach == 16

// ---- Public Caller-Owned Job Handle (64 bytes, 8-byte aligned) ----
struct AsyncFileJob, layout=c
	op:        u64 // +0  internal operation pointer; 0 = idle/released
	state:     u32 // +8  STATE_*
	kind:      u32 // +12 KIND_*
	result:    i64 // +16 bytes or negative error
	data:      u64 // +24 operation-owned result buffer (READ only)
	length:    u64 // +32 valid bytes in data / result byte count
	capacity:  u64 // +40 allocated result capacity
	thr_procs: u64 // +48 optional *const AsyncFileDarwinProcs (Darwin only; 0 = ERR_SPAWN)
	_rsv:      u64 // +56
end
assert AsyncFileJob.SIZE == 64
assert AsyncFileJob.ALIGN == 8
assert AsyncFileJob.op == 0
assert AsyncFileJob.state == 8
assert AsyncFileJob.kind == 12
assert AsyncFileJob.result == 16
assert AsyncFileJob.data == 24
assert AsyncFileJob.length == 32
assert AsyncFileJob.capacity == 40
assert AsyncFileJob.thr_procs == 48

// ---- Private Operation Mapping (272 bytes inside a 4096-byte zeroed mapping) ----
struct _Op, layout=c
	mtx:         sync.Mutex   // +0
	cv:          sync.Condvar // +8
	state:       u32          // +16 0=running, 1=done
	abandoned:   u32          // +20 0/1
	spawned:     u32          // +24 0=not spawned, 1=thread
	kind:        u32          // +28 KIND_*
	result:      i64          // +32
	path1:       u64          // +40
	path1_map:   u64          // +48
	path2:       u64          // +56
	path2_map:   u64          // +64
	payload:     u64          // +72
	payload_len: u64          // +80
	payload_map: u64          // +88
	data:        u64          // +96 result/transfer buffer
	data_len:    u64          // +104
	data_cap:    u64          // +112 mapping capacity (page multiple)
	max_bytes:   u64          // +120
	stack:       u64          // +128 Linux thread stack base
	stack_size:  u64          // +136
	thread:      thr.Thread   // +144 .. +207
	op_size:     u64          // +208
	darwin_create: u64        // +216 copied pthread_create callback
	darwin_join:   u64        // +224 copied pthread_join callback
	darwin_detach: u64        // +232 copied pthread_detach callback
	tmp_path:    u64          // +240 copy scratch sibling path mapping
	tmp_map:     u64          // +248
	tmp_hex:     u64          // +256 pointer to 16 hex chars inside tmp_path
	_pad:        u64          // +264
end
assert _Op.SIZE == 272
assert _Op.mtx == 0
assert _Op.cv == 8
assert _Op.state == 16
assert _Op.abandoned == 20
assert _Op.spawned == 24
assert _Op.kind == 28
assert _Op.result == 32
assert _Op.path1 == 40
assert _Op.path2 == 56
assert _Op.payload == 72
assert _Op.payload_len == 80
assert _Op.payload_map == 88
assert _Op.data == 96
assert _Op.data_len == 104
assert _Op.data_cap == 112
assert _Op.max_bytes == 120
assert _Op.stack == 128
assert _Op.stack_size == 136
assert _Op.thread == 144
assert _Op.op_size == 208
assert _Op.darwin_create == 216
assert _Op.darwin_join == 224
assert _Op.darwin_detach == 232
assert _Op.tmp_path == 240
assert _Op.tmp_map == 248
assert _Op.tmp_hex == 256
assert _Op.darwin_join == _Op.darwin_create + 8

// ---- Internal & Public Contracts ----

contract _strlen
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.arg1, abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

contract _copy_cstr
	inputs    abi.arg0
	outputs   abi.ret0, abi.ret1
	clobbers  abi.volatile, abi.lr, flags
	stack_max 256
	stack_net 0
end

contract _copy_bytes
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0, abi.ret1
	clobbers  abi.volatile, abi.lr, flags
	stack_max 256
	stack_net 0
end

contract _copy_mem
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   none
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

contract _write_hex16
	inputs    abi.arg0, abi.arg1
	outputs   none
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

contract _alloc_tmp_path
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.volatile, abi.lr, flags
	stack_max 256
	stack_net 0
end

contract _load_callbacks
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.volatile, abi.lr, flags
	stack_max 128
	stack_net 0
end

contract _close_fd
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.volatile, abi.lr, flags
	stack_max 128
	stack_net 0
end

contract _rename_path
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.volatile, abi.lr, flags
	stack_max 128
	stack_net 0
end

contract _open_excl
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.volatile, abi.lr, flags
	stack_max 160
	stack_net 0
end

contract _join_op
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.volatile, abi.lr, flags
	stack_max 128
	stack_net 0
end

contract _darwin_detach_cb
	callback
		inputs    abi.arg0
		outputs   abi.ret0
		clobbers  abi.volatile, abi.lr, flags
		stack_max 0
		stack_net 0
	end

	contract _darwin_join_cb
		callback
			inputs    abi.arg0, abi.arg1
			outputs   abi.ret0
			clobbers  abi.volatile, abi.lr, flags
			stack_max 0
			stack_net 0
		end

		contract _alloc_op
			inputs    abi.arg0, abi.arg1
			outputs   abi.ret0
			clobbers  abi.volatile, abi.lr, flags
			stack_max 192
			stack_net 0
		end

		contract _free_owned
			inputs    abi.arg0
			outputs   none
			clobbers  abi.volatile, abi.lr, flags
			stack_max 192
			stack_net 0
		end

		contract _free_op
			inputs    abi.arg0
			outputs   none
			clobbers  abi.volatile, abi.lr, flags
			stack_max 256
			stack_net 0
		end

		contract _do_read
			inputs    abi.arg0
			outputs   abi.ret0
			clobbers  abi.volatile, abi.lr, flags
			stack_max 512
			stack_net 0
		end

		contract _do_write
			inputs    abi.arg0
			outputs   abi.ret0
			clobbers  abi.volatile, abi.lr, flags
			stack_max 384
			stack_net 0
		end

		contract _do_copy
			inputs    abi.arg0
			outputs   abi.ret0
			clobbers  abi.volatile, abi.lr, flags
			stack_max 512
			stack_net 0
		end

		contract _worker_entry
			inputs    abi.arg0
			outputs   abi.ret0
			clobbers  abi.volatile, abi.lr, flags
			stack_max 640
			stack_net 0
		end

		contract _spawn_op
			inputs    abi.arg0
			outputs   abi.ret0
			clobbers  abi.volatile, abi.lr, flags
			stack_max 640
			stack_net 0
		end

		contract _snapshot_locked
			inputs    abi.arg0, abi.arg1
			outputs   none
			clobbers  abi.volatile_gp, flags
			stack_max 0
			stack_net 0
		end

		if_abi linux
			if_arch x86_64
				contract _linux_abandon_exit
					naked
					inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
					outputs   none
					clobbers  abi.volatile_gp, abi.syscall_clobbers, flags
					stack_max 64
					stack_net 0
					noreturn
				end
			elseif_arch aarch64
				contract _linux_abandon_exit
					naked
					inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
					outputs   none
					clobbers  abi.volatile_gp, abi.syscall_clobbers, flags
					stack_max 64
					stack_net 0
					noreturn
				end
			end
		end

		// hydro: function init(job: *AsyncFileJob)
		contract init
			inputs    abi.arg0
			outputs   none
			clobbers  abi.arg0, abi.t0, abi.t1, flags
			stack_max 0
			stack_net 0
		end

		// hydro: function read_start(job: *AsyncFileJob, path: *const u8, max_bytes: usize): i64
		contract read_start
			inputs    abi.arg0, abi.arg1, abi.arg2
			outputs   abi.ret0
			clobbers  abi.volatile, abi.lr, flags
			stack_max 1024
			stack_net 0
		end

		// hydro: function write_start(job: *AsyncFileJob, path: *const u8, src: *const u8, len: usize): i64
		contract write_start
			inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
			outputs   abi.ret0
			clobbers  abi.volatile, abi.lr, flags
			stack_max 1024
			stack_net 0
		end

		// hydro: function copy_start(job: *AsyncFileJob, src_path: *const u8, dst_path: *const u8): i64
		contract copy_start
			inputs    abi.arg0, abi.arg1, abi.arg2
			outputs   abi.ret0
			clobbers  abi.volatile, abi.lr, flags
			stack_max 1024
			stack_net 0
		end

		// hydro: function poll(job: *AsyncFileJob): i64
		contract poll
			inputs    abi.arg0
			outputs   abi.ret0
			clobbers  abi.volatile, abi.lr, flags
			stack_max 192
			stack_net 0
		end

		// hydro: function wait(job: *AsyncFileJob, timeout_ns: u64): i64
		contract wait
			inputs    abi.arg0, abi.arg1
			outputs   abi.ret0
			clobbers  abi.volatile, abi.lr, flags
			stack_max 256
			stack_net 0
		end

		// hydro: function release(job: *AsyncFileJob): i64
		contract release
			inputs    abi.arg0
			outputs   abi.ret0
			clobbers  abi.volatile, abi.lr, flags
			stack_max 320
			stack_net 0
		end

		// hydro: function abandon(job: *AsyncFileJob): i64
		contract abandon
			inputs    abi.arg0
			outputs   abi.ret0
			clobbers  abi.volatile, abi.lr, flags
			stack_max 320
			stack_net 0
		end

		// hydro: function start_read(job: *AsyncFileJob, path: *const u8, max_bytes: usize): i64
		alias start_read  = read_start
		// hydro: function start_write(job: *AsyncFileJob, path: *const u8, src: *const u8, len: usize): i64
		alias start_write = write_start
		// hydro: function start_copy(job: *AsyncFileJob, src_path: *const u8, dst_path: *const u8): i64
		alias start_copy  = copy_start

		// ============================================================================
		// Implementation
		// ============================================================================

		region text, align=16

		// _strlen(arg0=ptr) -> ret0=byte length excluding NUL
		align 4
		_strlen:
			do
				let p @ abi.arg0, res @ abi.ret0
				let n @ abi.t0, c @ abi.t1

				n = 0
				c = mem8[p]
				while c ~= 0 do
					n += 1
					c = mem8[p + n]
				end
				res = n
				ret
			end

		// _copy_mem(arg0=dst, arg1=src, arg2=len) — 8-byte bulk copy + byte tail
		align 4
		_copy_mem:
			do
				let dst @ abi.arg0, src @ abi.arg1, len @ abi.arg2
				let v @ abi.t0, w @ abi.t1
				while len >=u 8 do
					v = mem64[src]
					mem64[dst] = v
					dst += 8
					src += 8
					len -= 8
				end
				while len ~= 0 do
					w = mem8[src]
					mem8[dst] = w
					dst += 1
					src += 1
					len -= 1
				end
				ret
			end

		// _write_hex16(arg0=dst_hex, arg1=token) — write 16 lowercase hex digits + NUL
		align 4
		_write_hex16:
			do
				let p @ abi.arg0, tok @ abi.arg1, cnt @ abi.arg2
				let t0 @ abi.t0, t1 @ abi.t1
				p += 16
				t0 = 0
				mem8[p] = t0
				cnt = 16
				while cnt ~= 0 do
					p -= 1
					t0 = tok
					t0 &= 15
					t1 = 10
					if t0 <u t1 then
						t0 += 48 // '0'
					else
						t0 += 87 // 'a' - 10
					end
					mem8[p] = t0
					tok >>= 4
					cnt -= 1
				end
				ret
			end

		// _copy_cstr(arg0=src_cstr) -> (ret0=owned ptr or 0, ret1=page-rounded map size)
		align 4
		_copy_cstr:
			do
				let src @ abi.s0, copy_len @ abi.s1, map_sz @ abi.s2, dst @ abi.s3
				let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, res @ abi.ret0, res1 @ abi.ret1

				frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, align 16
					src = a0
					a0 = src
					invoke _strlen
					copy_len = res
					copy_len += 1
					map_sz = copy_len
					map_sz += PAGE_BYTES - 1
					map_sz &= -PAGE_BYTES
					if map_sz == 0 then
						res = 0
						res1 = 0
						goto .done
					end
					a0 = map_sz
					invoke vm.alloc_rw
					if res == 0 then
						res1 = 0
						goto .done
					end
					dst = res
					a0 = dst
					a1 = src
					a2 = copy_len
					invoke _copy_mem
					res = dst
					res1 = map_sz
					.done:
				end
				ret
			end

		// _copy_bytes(arg0=src, arg1=len) -> (ret0=owned ptr or 0, ret1=page-rounded map size)
		// len == 0 returns (0, 0) without allocating.
		align 4
		_copy_bytes:
			do
				let src @ abi.s0, copy_len @ abi.s1, map_sz @ abi.s2, dst @ abi.s3
				let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, res @ abi.ret0, res1 @ abi.ret1

				frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, align 16
					src = a0
					copy_len = a1
					if copy_len == 0 then
						res = 0
						res1 = 0
						goto .done
					end
					if src == 0 then
						res = 0
						res1 = 0
						goto .done
					end
					map_sz = copy_len
					map_sz += PAGE_BYTES - 1
					map_sz &= -PAGE_BYTES
					if map_sz == 0 then
						res = 0
						res1 = 0
						goto .done
					end
					a0 = map_sz
					invoke vm.alloc_rw
					if res == 0 then
						res1 = 0
						goto .done
					end
					dst = res
					a0 = dst
					a1 = src
					a2 = copy_len
					invoke _copy_mem
					res = dst
					res1 = map_sz
					.done:
				end
				ret
			end

		// _alloc_tmp_path(arg0=op, arg1=token) -> 0 or negative error
		// Builds dest_path + ".aftmp-" + 16 hex digits + NUL in an operation-owned mapping.
		align 4
		_alloc_tmp_path:
			do
				let op @ abi.s0, token @ abi.s1, dst @ abi.s2, map_sz @ abi.s3, dlen @ abi.s4
				let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, res @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1

				frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
					op = a0
					token = a1
					a0 = mem64[op + _Op.path2]
					invoke _strlen
					dlen = res
					t0 = dlen
					t0 += TMP_EXTRA
					map_sz = t0
					map_sz += PAGE_BYTES - 1
					map_sz &= -PAGE_BYTES
					if map_sz == 0 then
						movi @res, ERR_NOMEM
						goto .done
					end
					a0 = map_sz
					invoke vm.alloc_rw
					if res == 0 then
						movi @res, ERR_NOMEM
						goto .done
					end
					dst = res
					a0 = dst
					a1 = mem64[op + _Op.path2]
					a2 = dlen
					invoke _copy_mem

					// suffix ".aftmp-"
					t1 = dst
					t1 += dlen
					t0 = 46
					mem8[t1 + 0] = t0
					t0 = 97
					mem8[t1 + 1] = t0
					t0 = 102
					mem8[t1 + 2] = t0
					t0 = 116
					mem8[t1 + 3] = t0
					t0 = 109
					mem8[t1 + 4] = t0
					t0 = 112
					mem8[t1 + 5] = t0
					t0 = 45
					mem8[t1 + 6] = t0
					t0 = t1
					t0 += TMP_SUFFIX_LEN
					mem64[op + _Op.tmp_hex] = t0
					mem64[op + _Op.tmp_path] = dst
					mem64[op + _Op.tmp_map] = map_sz
					a0 = t0
					a1 = token
					invoke _write_hex16
					res = 0
					.done:
				end
				ret
			end

		// _alloc_op(arg0=kind, arg1=max_bytes) -> ret0=op or 0
		align 4
		_alloc_op:
			do
				let kind @ abi.s0, maxb @ abi.s1, op @ abi.s2
				let a0 @ abi.arg0, a1 @ abi.arg1, res @ abi.ret0
				let t0 @ abi.t0

				frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
					kind = a0
					maxb = a1
					a0 = OP_MAP_BYTES
					invoke vm.alloc_rw
					if res == 0 then
						res = 0
						goto .done
					end
					op = res
					t0 = 0
					mem32[op + _Op.state] = t0:32
					mem32[op + _Op.abandoned] = t0:32
					mem32[op + _Op.spawned] = t0:32
					mem32[op + _Op.kind] = kind:32
					mem64[op + _Op.result] = t0
					mem64[op + _Op.max_bytes] = maxb
					t0 = OP_MAP_BYTES
					mem64[op + _Op.op_size] = t0

					a0 = op
					invoke sync.mutex_init
					a0 = op
					a0 += _Op.cv
					invoke sync.cond_init
					res = op
					.done:
				end
				ret
			end

		// _free_owned(arg0=op) — frees path/payload/result/scratch-path mappings
		align 4
		_free_owned:
			do
				let op @ abi.s0, p @ abi.s1, sz @ abi.s2
				let a0 @ abi.arg0, a1 @ abi.arg1

				frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
					op = a0

					p = mem64[op + _Op.path1]
					if p ~= 0 then
						sz = mem64[op + _Op.path1_map]
						a0 = p
						a1 = sz
						invoke vm.free
					end

					p = mem64[op + _Op.path2]
					if p ~= 0 then
						sz = mem64[op + _Op.path2_map]
						a0 = p
						a1 = sz
						invoke vm.free
					end

					p = mem64[op + _Op.payload]
					if p ~= 0 then
						sz = mem64[op + _Op.payload_map]
						a0 = p
						a1 = sz
						invoke vm.free
					end

					p = mem64[op + _Op.data]
					if p ~= 0 then
						sz = mem64[op + _Op.data_cap]
						a0 = p
						a1 = sz
						invoke vm.free
					end

					p = mem64[op + _Op.tmp_path]
					if p ~= 0 then
						sz = mem64[op + _Op.tmp_map]
						a0 = p
						a1 = sz
						invoke vm.free
					end
				end
				ret
			end

		// _free_op(arg0=op) — frees owned buffers, Linux stack, and operation mapping
		align 4
		_free_op:
			do
				let op @ abi.s0, p @ abi.s1, sz @ abi.s2
				let a0 @ abi.arg0, a1 @ abi.arg1

				frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
					op = a0
					a0 = op
					invoke _free_owned

					p = mem64[op + _Op.stack]
					if p ~= 0 then
						sz = mem64[op + _Op.stack_size]
						a0 = p
						a1 = sz
						invoke vm.free
					end

					sz = mem64[op + _Op.op_size]
					a0 = op
					a1 = sz
					invoke vm.free
				end
				ret
			end

		// _do_read(arg0=op) -> ret0=bytes read or negative error
		align 4
		_do_read:
			do
				let op @ abi.s0, fd @ abi.s1, buf @ abi.s2, cap @ abi.s3, total @ abi.s4
				let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
				let res @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
				frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(maxb: u64, newcap: u64, newbuf: u64, avail: u64, probe: u8[8], err: i64), align 16
					op = a0
					t0 = mem64[op + _Op.max_bytes]
					mem64[stack + frame.maxb] = t0
					movi @cap, INITIAL_READ_BYTES
					if t0 ~= 0 then
						if t0 <u cap then
							cap = t0
							cap += PAGE_BYTES - 1
							cap &= -PAGE_BYTES
							if cap == 0 then
								movi @cap, PAGE_BYTES
							end
						end
					end
					a0 = cap
					invoke vm.alloc_rw
					if res == 0 then
						movi @res, ERR_NOMEM
						goto .ret
					end
					buf = res
					t0 = 0
					mem64[op + _Op.data] = buf
					mem64[op + _Op.data_len] = t0
					mem64[op + _Op.data_cap] = cap

					a0 = mem64[op + _Op.path1]
					invoke osfs.open_ro
					if res <s 0 then
						goto .ret
					end
					fd = res
					total = 0
					t0 = 0
					mem64[stack + frame.err] = t0

					.loop:
					t0 = mem64[op + _Op.max_bytes]
					mem64[stack + frame.maxb] = t0
					if t0 ~= 0 then
						if total == t0 then
							// Probe one byte to detect truncation past max_bytes
							.repeat_probe:
							a0 = fd
							addr_stack @a1, frame.probe
							a2 = 1
							invoke osfs.read
							t0 = _EINTR
							if res == t0 then
								goto .repeat_probe
							end
							if res >s 0 then
								movi @t0, ERR_NOSPACE
								mem64[stack + frame.err] = t0
							elseif res <s 0 then
								mem64[stack + frame.err] = res
							else
								t0 = 0
								mem64[stack + frame.err] = t0
							end
							goto .close_fd
						end
					end

					if total == cap then
						t0 = cap
						t0 <<= 1
						mem64[stack + frame.newcap] = t0
						if t0 == 0 then
							movi @t0, ERR_NOMEM
							mem64[stack + frame.err] = t0
							goto .close_fd
						end
						t1 = mem64[stack + frame.maxb]
						if t1 ~= 0 then
							if t0 >u t1 then
								t0 = t1
								t0 += PAGE_BYTES - 1
								t0 &= -PAGE_BYTES
								if t0 >u cap then
									mem64[stack + frame.newcap] = t0
								end
							end
						end
						t1 = mem64[stack + frame.newcap]
						a0 = buf
						a1 = cap
						a2 = t1
						invoke vm.remap
						if res == 0 then
							movi @t0, ERR_NOMEM
							mem64[stack + frame.err] = t0
							goto .close_fd
						end
						buf = res
						cap = mem64[stack + frame.newcap]
						mem64[op + _Op.data] = buf
						mem64[op + _Op.data_cap] = cap
					end

					t0 = cap
					t0 -= total
					t1 = mem64[stack + frame.maxb]
					if t1 ~= 0 then
						t1 -= total
						if t0 >u t1 then
							t0 = t1
						end
					end
					movi @t1, IO_CHUNK_MAX
					if t0 >u t1 then
						t0 = t1
					end
					mem64[stack + frame.avail] = t0

					.repeat_read:
					a0 = fd
					a1 = buf
					a1 += total
					a2 = mem64[stack + frame.avail]
					invoke osfs.read
					t0 = _EINTR
					if res == t0 then
						goto .repeat_read
					end
					if res >s 0 then
						total += res
						mem64[op + _Op.data_len] = total
						goto .loop
					elseif res == 0 then
						t0 = 0
						mem64[stack + frame.err] = t0
						goto .close_fd
					else
						mem64[stack + frame.err] = res
						goto .close_fd
					end

					.close_fd:
					a0 = fd
					invoke _close_fd
					t1 = mem64[stack + frame.err]
					if t1 == 0 then
						mem64[stack + frame.err] = res
					end
					t0 = mem64[stack + frame.err]
					if t0 == 0 then
						res = total
					else
						res = t0
					end
					.ret:
				end
				ret
			end

		// _do_write(arg0=op) -> ret0=bytes written or negative error
		align 4
		_do_write:
			do
				let op @ abi.s0, fd @ abi.s1, ptr @ abi.s2, rem @ abi.s3, off @ abi.s4
				let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
				let res @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1

				frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(err: i64), align 16
					op = a0
					a0 = mem64[op + _Op.path1]
					invoke osfs.open_write_trunc
					if res <s 0 then
						goto .ret
					end
					fd = res
					ptr = mem64[op + _Op.payload]
					rem = mem64[op + _Op.payload_len]
					off = 0
					t0 = 0
					mem64[stack + frame.err] = t0

					while rem ~= 0 do
						t0 = rem
						movi @t1, IO_CHUNK_MAX
						if t0 >u t1 then
							t0 = t1
						end
						a0 = fd
						a1 = ptr
						a1 += off
						a2 = t0
						invoke osfs.write
						t0 = _EINTR
						if res == t0 then
							goto .write_retry
						end
						if res >s 0 then
							off += res
							rem -= res
						elseif res == 0 then
							movi @t0, ERR_IO
							mem64[stack + frame.err] = t0
							break
						else
							mem64[stack + frame.err] = res
							break
						end
						.write_retry:
					end

					a0 = fd
					invoke _close_fd
					t1 = mem64[stack + frame.err]
					if t1 == 0 then
						mem64[stack + frame.err] = res
					end
					t0 = mem64[stack + frame.err]
					if t0 == 0 then
						res = off
					else
						res = t0
					end
					.ret:
				end
				ret
			end

		// _do_copy(arg0=op) -> ret0=bytes copied or negative error
		// Writes an exclusive sibling scratch file, verifies close, then atomically replaces
		// the destination on success. Same-file/hardlink/symlink sources are never truncated.
		align 4
		_do_copy:
			do
				let op @ abi.s0, src_fd @ abi.s1, dst_fd @ abi.s2, buf @ abi.s3, total @ abi.s4
				let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
				let res @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
				frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(off: u64, rem: u64, err: i64, token: u64), align 16
					op = a0
					// Build a unique sibling scratch path before any destination change.
					invoke tm.clock_monotonic_ns
					mem64[stack + frame.token] = res
					invoke thr.current_id
					t0 = res
					t0 <<= 32
					t1 = mem64[stack + frame.token]
					t1 ^= t0
					t1 ^= op
					mem64[stack + frame.token] = t1
					a0 = op
					a1 = t1
					invoke _alloc_tmp_path
					if res <s 0 then
						goto .ret
					end

					a0 = mem64[op + _Op.path1]
					invoke osfs.open_ro
					if res <s 0 then
						goto .ret
					end
					src_fd = res

					// Open exclusive scratch sibling; retry with a fresh hex suffix on collision.
					.open_tmp:
					a0 = mem64[op + _Op.tmp_path]
					invoke _open_excl
					if res >=s 0 then
						goto .tmp_ok
					end
					movi @t0, ERR_EXISTS
					if res ~= t0 then
						mem64[stack + frame.err] = res
						goto .close_src_only
					end
					t0 = mem64[stack + frame.token]
					t0 += 1
					mem64[stack + frame.token] = t0
					a0 = mem64[op + _Op.tmp_hex]
					a1 = t0
					invoke _write_hex16
					goto .open_tmp

					.tmp_ok:
					dst_fd = res
					movi @a0, COPY_BUF_BYTES
					invoke vm.alloc_rw
					if res == 0 then
						movi @t0, ERR_NOMEM
						mem64[stack + frame.err] = t0
						goto .close_dst_src_remove
					end
					buf = res
					total = 0
					t0 = 0
					mem64[stack + frame.err] = t0

					.copy_loop:
					.repeat_cread:
					a0 = src_fd
					a1 = buf
					movi @a2, COPY_BUF_BYTES
					invoke osfs.read
					t0 = _EINTR
					if res == t0 then
						goto .repeat_cread
					end
					if res <s 0 then
						mem64[stack + frame.err] = res
						goto .copy_done
					end
					if res == 0 then
						goto .copy_done
					end

					t0 = 0
					mem64[stack + frame.off] = t0
					mem64[stack + frame.rem] = res
					.copy_write_loop:
					t0 = mem64[stack + frame.rem]
					if t0 == 0 then
						goto .copy_next
					end
					.repeat_cwrite:
					a0 = dst_fd
					a1 = buf
					t0 = mem64[stack + frame.off]
					a1 += t0
					a2 = mem64[stack + frame.rem]
					invoke osfs.write
					t0 = _EINTR
					if res == t0 then
						goto .repeat_cwrite
					end
					if res >s 0 then
						t0 = mem64[stack + frame.off]
						t0 += res
						mem64[stack + frame.off] = t0
						t1 = mem64[stack + frame.rem]
						t1 -= res
						mem64[stack + frame.rem] = t1
						goto .copy_write_loop
					elseif res == 0 then
						movi @t0, ERR_IO
						mem64[stack + frame.err] = t0
						goto .copy_done
					else
						mem64[stack + frame.err] = res
						goto .copy_done
					end

					.copy_next:
					t0 = mem64[stack + frame.off]
					total += t0
					goto .copy_loop

					.copy_done:
					a0 = buf
					movi @a1, COPY_BUF_BYTES
					invoke vm.free
					// Propagate delayed destination close errors before replacing destination.
					a0 = dst_fd
					invoke _close_fd
					t1 = res
					t0 = mem64[stack + frame.err]
					if t0 == 0 then
						mem64[stack + frame.err] = t1
					end
					// Propagate source close errors if no prior error.
					a0 = src_fd
					invoke _close_fd
					t1 = res
					t0 = mem64[stack + frame.err]
					if t0 == 0 then
						mem64[stack + frame.err] = t1
					end
					t0 = mem64[stack + frame.err]
					if t0 ~= 0 then
						goto .remove_tmp_fail
					end
					// Atomic replace only after complete write + successful close.
					a0 = mem64[op + _Op.tmp_path]
					a1 = mem64[op + _Op.path2]
					invoke _rename_path
					if res ~= 0 then
						mem64[stack + frame.err] = res
						goto .remove_tmp_fail
					end
					res = total
					goto .ret

					.close_src_only:
					a0 = src_fd
					invoke _close_fd
					res = mem64[stack + frame.err]
					goto .ret

					.close_dst_src_remove:
					a0 = dst_fd
					invoke _close_fd
					a0 = src_fd
					invoke _close_fd

					.remove_tmp_fail:
					a0 = mem64[op + _Op.tmp_path]
					invoke osfs.remove
					res = mem64[stack + frame.err]
					.ret:
				end
				ret
			end

		// _worker_entry(arg0=op) -> ret0=0
		align 4
		_worker_entry:
			do
				let op @ abi.s0, res @ abi.ret0, kind @ abi.s1, abandoned @ abi.s2
				let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
				let t0 @ abi.t0

				frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
					op = a0
					kind:32 = mem32[op + _Op.kind]
					if kind:32 == KIND_READ then
						a0 = op
						invoke _do_read
					elseif kind:32 == KIND_WRITE then
						a0 = op
						invoke _do_write
					elseif kind:32 == KIND_COPY then
						a0 = op
						invoke _do_copy
					else
						movi @res, ERR_INVALID
					end
					kind = res

					a0 = op
					a0 += _Op.mtx
					invoke sync.mutex_lock
					mem64[op + _Op.result] = kind
					t0 = mem32[op + _Op.kind]
					if t0:32 ~= KIND_READ then
						if kind >s 0 then
							mem64[op + _Op.data_len] = kind
						else
							t0 = 0
							mem64[op + _Op.data_len] = t0
						end
					end
					t0 = 1
					mem32[op + _Op.state] = t0:32
					abandoned:32 = mem32[op + _Op.abandoned]
					a0 = op
					a0 += _Op.mtx
					invoke sync.mutex_unlock
					a0 = op
					a0 += _Op.cv
					invoke sync.cond_broadcast

					if abandoned:32 ~= 0 then
						// Abandoned late completion: free owned buffers and self-clean.
						a0 = op
						invoke _abandon_cleanup
					end
					res = 0
					.worker_done:
				end
				ret
			end

		// Platform helpers: callback validation, close/rename/open-exclusive normalization,
		// join, spawn, and abandoned cleanup.

		if_abi linux
			align 4
			_load_callbacks:
				do
					let res @ abi.ret0
					res = 0
					ret
				end

			align 4
			_close_fd:
				do
					let res @ abi.ret0
					frame save abi.lr, align 16
						invoke osfs.close
						if res >s 0 then
							res = 0
						end
					end
					ret
				end

			align 4
			_rename_path:
				do
					let res @ abi.ret0
					frame save abi.lr, align 16
						invoke osfs.rename
						if res >s 0 then
							res = 0
						end
					end
					ret
				end

			align 4
			_open_excl:
				do
					let res @ abi.ret0, t0 @ abi.t0
					frame save abi.lr, align 16
						invoke osfs.open_excl_temp
						movi @t0, _NEEXIST
						if res == t0 then
							movi @res, ERR_EXISTS
						end
					end
					ret
				end

			align 4
			_join_op:
				do
					let res @ abi.ret0
					let a0 @ abi.arg0
					frame save abi.lr, align 16
						a0 += _Op.thread
						invoke thr.join
					end
					ret
				end

			align 4
			_spawn_op:
				do
					let op @ abi.s0, res @ abi.ret0, t0 @ abi.t0
					let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3

					frame save abi.lr, abi.s0, locals(ts: thr.ThreadStack), align 16
						op = a0
						movi @a0, STACK_BYTES
						invoke vm.alloc_rw
						if res == 0 then
							movi @res, ERR_NOMEM
							goto .done
						end
						mem64[op + _Op.stack] = res
						movi @t0, STACK_BYTES
						mem64[op + _Op.stack_size] = t0
						mem64[stack + frame.ts + thr.ThreadStack.base] = res
						mem64[stack + frame.ts + thr.ThreadStack.size] = t0

						a0 = op
						a0 += _Op.thread
						addr.near @a1, _worker_entry
						a2 = op
						addr_stack @a3, frame.ts
						invoke thr.spawn
						if res ~= 0 then
							t0 = mem64[op + _Op.stack]
							if t0 ~= 0 then
								a0 = t0
								movi @a1, STACK_BYTES
								invoke vm.free
								t0 = 0
								mem64[op + _Op.stack] = t0
							end
							movi @res, ERR_SPAWN
							goto .done
						end
						t0 = 1
						mem32[op + _Op.spawned] = t0:32
						res = 0
						.done:
					end
					ret
				end

			contract _abandon_cleanup
				inputs    abi.arg0
				outputs   none
				clobbers  abi.volatile, abi.lr, flags
				stack_max 320
				stack_net 0
				noreturn
			end

			align 4
			_abandon_cleanup:
				do
					let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
					frame locals(op: u64), align 16
						mem64[stack + frame.op] = a0
						a0 = mem64[stack + frame.op]
						invoke _free_owned
						// Block signals, clear clear_child_tid, switch to op cleanup stack,
						// unmap own stack and op, exit thread.
						a0 = mem64[stack + frame.op]
						a1 = mem64[a0 + _Op.stack]
						a2 = mem64[a0 + _Op.stack_size]
						a3 = mem64[a0 + _Op.op_size]
						invoke _linux_abandon_exit
					end
				end
		elseif_abi darwin
			align 4
			_load_callbacks:
				do
					let op @ abi.s0, ptr @ abi.s1, res @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
					let a0 @ abi.arg0, a1 @ abi.arg1
					frame save abi.lr, abi.s0, abi.s1, align 16
						op = a0
						ptr = a1
						if ptr == 0 then
							movi @res, ERR_SPAWN
							goto .done
						end
						t0 = mem64[ptr + AsyncFileDarwinProcs.pthread_create]
						if t0 == 0 then
							movi @res, ERR_SPAWN
							goto .done
						end
						t1 = mem64[ptr + AsyncFileDarwinProcs.pthread_join]
						if t1 == 0 then
							movi @res, ERR_SPAWN
							goto .done
						end
						mem64[op + _Op.darwin_create] = t0
						mem64[op + _Op.darwin_join] = t1
						t0 = mem64[ptr + AsyncFileDarwinProcs.pthread_detach]
						if t0 == 0 then
							movi @res, ERR_SPAWN
							goto .done
						end
						mem64[op + _Op.darwin_detach] = t0
						res = 0
						.done:
					end
					ret
				end

			align 4
			_close_fd:
				do
					let res @ abi.ret0
					frame save abi.lr, align 16
						invoke osfs.close
						if res >s 0 then
							res = 0
						end
					end
					ret
				end

			align 4
			_rename_path:
				do
					let res @ abi.ret0
					frame save abi.lr, align 16
						invoke osfs.rename
						if res >s 0 then
							res = 0
						end
					end
					ret
				end

			align 4
			_open_excl:
				do
					let res @ abi.ret0, t0 @ abi.t0
					frame save abi.lr, align 16
						invoke osfs.open_excl_temp
						movi @t0, _NEEXIST
						if res == t0 then
							movi @res, ERR_EXISTS
						end
					end
					ret
				end

			align 4
			_join_op:
				do
					let op @ abi.s0, res @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
					let a0 @ abi.arg0, a1 @ abi.arg1
					frame save abi.lr, abi.s0, align 16
						op = a0
						t0 = mem64[op + _Op.thread]
						if t0 == 0 then
							movi @res, ERR_INVALID
							goto .done
						end
						a0 = t0
						a1 = 0
						t1 = mem64[op + _Op.darwin_join]
						invoke_ind @t1 // advise:contract _darwin_join_cb
						if res ~= 0 then
							if res >s 0 then
								t0 = 0
								t0 -= res
								res = t0
							end
							goto .done
						end
						t0 = 0
						mem64[op + _Op.thread] = t0
						res = 0
						.done:
					end
					ret
				end

			align 4
			_spawn_op:
				do
					let op @ abi.s0, res @ abi.ret0, t0 @ abi.t0
					let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3

					frame save abi.lr, abi.s0, locals(ts: thr.ThreadStack), align 16
						op = a0
						// Validated create/join callbacks were copied into op by _load_callbacks.
						t0 = op
						t0 += _Op.darwin_create
						mem64[stack + frame.ts + thr.ThreadStack.base] = t0
						t0 = 0
						mem64[stack + frame.ts + thr.ThreadStack.size] = t0

						a0 = op
						a0 += _Op.thread
						addr.near @a1, _worker_entry
						a2 = op
						addr_stack @a3, frame.ts
						invoke thr.spawn
						if res ~= 0 then
							movi @res, ERR_SPAWN
							goto .done
						end
						t0 = 1
						mem32[op + _Op.spawned] = t0:32
						res = 0
						.done:
					end
					ret
				end

			contract _abandon_cleanup
				inputs    abi.arg0
				outputs   none
				clobbers  abi.volatile, abi.lr, flags
				stack_max 320
				stack_net 0
			end

			align 4
			_abandon_cleanup:
				do
					let op @ abi.s0, t0 @ abi.t0
					let a0 @ abi.arg0, a1 @ abi.arg1
					frame save abi.lr, abi.s0, align 16
						op = a0
						t0 = mem64[op + _Op.thread]
						if t0 ~= 0 then
							a0 = t0
							t0 = mem64[op + _Op.darwin_detach]
							invoke_ind @t0 // advise:contract _darwin_detach_cb
						end
						a0 = op
						invoke _free_owned
						t0 = mem64[op + _Op.op_size]
						a0 = op
						a1 = t0
						invoke vm.free
					end
					ret
				end
		elseif_abi win64
			align 4
			_load_callbacks:
				do
					let res @ abi.ret0
					res = 0
					ret
				end

			align 4
			_close_fd:
				do
					let res @ abi.ret0
					frame save abi.lr, align 16
						invoke osfs.close
						if res == 0 then
							movi @res, ERR_IO
						else
							res = 0
						end
					end
					ret
				end

			align 4
			_rename_path:
				do
					let res @ abi.ret0
					frame save abi.lr, align 16
						invoke osfs.rename
						if res == 0 then
							movi @res, ERR_IO
						else
							res = 0
						end
					end
					ret
				end

			align 4
			_open_excl:
				do
					let path @ abi.s0, res @ abi.ret0, t0 @ abi.t0
					let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
					frame save abi.lr, abi.s0, align 16
						path = a0
						a0 = path
						movi @a1, 0xc0000000 // GENERIC_READ | GENERIC_WRITE
						a2 = w32.CREATE_NEW
						a3 = w32.FILE_ATTRIBUTE_NORMAL
						invoke osfs.open
						movi @t0, -1
						if res == t0 then
							// Distinguish CREATE_NEW collision from other open failures.
							a0 = path
							invoke osfs.exists
							if res ~= 0 then
								movi @res, ERR_EXISTS
							else
								movi @res, -1
							end
						end
					end
					ret
				end

			align 4
			_join_op:
				do
					let op @ abi.s0, res @ abi.ret0, t0 @ abi.t0
					let a0 @ abi.arg0, a1 @ abi.arg1
					frame save abi.lr, abi.s0, align 16
						op = a0
						t0 = mem64[op + _Op.thread]
						if t0 == 0 then
							movi @res, ERR_INVALID
							goto .done
						end
						a0 = t0
						movi @a1, 0xffffffff // INFINITE
						invoke sync.event_wait
						if res ~= 0 then
							// Retain handle + operation mapping on failed wait.
							movi @res, ERR_IO
							goto .done
						end
						a0 = mem64[op + _Op.thread]
						invoke sync.handle_close
						if res == 0 then
							movi @res, ERR_IO
							goto .done
						end
						t0 = 0
						mem64[op + _Op.thread] = t0
						res = 0
						.done:
					end
					ret
				end

			align 4
			_spawn_op:
				do
					let op @ abi.s0, res @ abi.ret0, t0 @ abi.t0
					let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3

					frame save abi.lr, abi.s0, locals(ts: thr.ThreadStack), align 16
						op = a0
						t0 = 0
						mem64[stack + frame.ts + thr.ThreadStack.base] = t0
						mem64[stack + frame.ts + thr.ThreadStack.size] = t0

						a0 = op
						a0 += _Op.thread
						addr.near @a1, _worker_entry
						a2 = op
						addr_stack @a3, frame.ts
						invoke thr.spawn
						if res ~= 0 then
							movi @res, ERR_SPAWN
							goto .done
						end
						t0 = 1
						mem32[op + _Op.spawned] = t0:32
						res = 0
						.done:
					end
					ret
				end

			contract _abandon_cleanup
				inputs    abi.arg0
				outputs   none
				clobbers  abi.volatile, abi.lr, flags
				stack_max 320
				stack_net 0
			end

			align 4
			_abandon_cleanup:
				do
					let op @ abi.s0, t0 @ abi.t0
					let a0 @ abi.arg0, a1 @ abi.arg1
					frame save abi.lr, abi.s0, align 16
						op = a0
						a0 = op
						invoke _free_owned
						t0 = mem64[op + _Op.thread]
						if t0 ~= 0 then
							a0 = t0
							invoke sync.handle_close
						end
						t0 = mem64[op + _Op.op_size]
						a0 = op
						a1 = t0
						invoke vm.free
					end
					ret
				end
		end

		// _snapshot_locked(arg0=op, arg1=job) — copy completed op state into caller job (mutex held)
		align 4
		_snapshot_locked:
			do
				let op @ abi.arg0, job @ abi.arg1, t0 @ abi.t0, t1 @ abi.t1
				t0 = mem64[op + _Op.result]
				mem64[job + AsyncFileJob.result] = t0
				t0 = mem64[op + _Op.data]
				mem64[job + AsyncFileJob.data] = t0
				t0 = mem64[op + _Op.data_len]
				mem64[job + AsyncFileJob.length] = t0
				t0 = mem64[op + _Op.data_cap]
				mem64[job + AsyncFileJob.capacity] = t0
				t1 = STATE_DONE
				mem32[job + AsyncFileJob.state] = t1:32
				ret
			end

		if_abi linux
			if_arch x86_64
				// _linux_abandon_exit(op, stack_base, stack_size, op_size) [noreturn]
				// Blocks all signals and clears clear_child_tid via set_tid_address(NULL)
				// BEFORE switching stacks or unmapping the operation mapping, then unmaps
				// the old thread stack and operation page and exits without touching either.
				align 16
				_linux_abandon_exit:
					mov r8, rdi
					mov r9, rdi // advise:ignore address-arithmetic
					add r9, rcx // r9 = op top
					mov qword [r9 - 128], r8
					mov qword [r9 - 120], rcx
					mov qword [r9 - 112], rsi
					mov qword [r9 - 104], rdx
					mov qword [r9 - 96], -1

					// rt_sigprocmask(SIG_BLOCK, all-signals-mask, NULL, 8) on old stack
					xor edi, edi
					lea rsi, [r9 - 96]
					xor edx, edx
					mov r10d, 8
					mov eax, sys.SYS_RT_SIGPROCMASK
					syscall

					// set_tid_address(NULL): kernel CLONE_CHILD_CLEARTID must not write into op
					xor edi, edi
					mov eax, _SYS_SET_TID_ADDRESS
					syscall

					// Switch to operation mapping as cleanup stack.
					mov r8, r9
					sub r8, 64
					mov rsp, r8 // advise:stack-reset

					// munmap(old stack, stack_size)
					mov rdi, qword [r9 - 112]
					mov rsi, qword [r9 - 104]
					mov eax, sys.SYS_MUNMAP
					syscall

					// munmap(op, op_size)
					mov rdi, qword [r9 - 128]
					mov rsi, qword [r9 - 120]
					mov eax, sys.SYS_MUNMAP
					syscall

					// SYS_EXIT(0) immediately; no user stack access after this point.
					xor edi, edi
					mov eax, sys.SYS_EXIT
					syscall
					ud2
				elseif_arch aarch64
					align 4
				_linux_abandon_exit:
					mov x9, x0
					add x9, x9, x3 // x9 = op top
					str x0, [x9, -128]
					str x3, [x9, -120]
					str x1, [x9, -112]
					str x2, [x9, -104]
					mov x10, -1
					str x10, [x9, -96]

					// rt_sigprocmask(SIG_BLOCK, all-signals-mask, NULL, 8) on old stack
					mov x0, 0
					sub x1, x9, 96
					mov x2, 0
					mov x3, 8
					mov x8, sys.SYS_RT_SIGPROCMASK
					svc 0

					// set_tid_address(NULL): kernel CLONE_CHILD_CLEARTID must not write into op
					mov x0, 0
					mov x8, _SYS_SET_TID_ADDRESS
					svc 0

					// Switch to operation mapping as cleanup stack.
					sub x10, x9, 64
					mov sp, x10 // advise:stack-reset

					// munmap(old stack, stack_size)
					ldr x0, [x9, -112]
					ldr x1, [x9, -104]
					mov x8, sys.SYS_MUNMAP
					svc 0

					// munmap(op, op_size)
					ldr x0, [x9, -128]
					ldr x1, [x9, -120]
					mov x8, sys.SYS_MUNMAP
					svc 0

					// SYS_EXIT(0) immediately; no user stack access after this point.
					mov x0, 0
					mov x8, sys.SYS_EXIT
					svc 0
					brk #0
			end
		end

		// init(job: *AsyncFileJob)
		align 4
		init:
			do
				let job @ abi.arg0, idx @ abi.t0, z @ abi.t1
				if job == 0 then
					ret
				end
				idx = 0
				z = 0
				while idx <u AsyncFileJob.SIZE do
					mem8[job + idx] = z
					idx += 1
				end
				ret
			end

		// read_start(job, path, max_bytes) -> 0 accepted or negative
		align 4
		read_start:
			do
				let job @ abi.s0, path @ abi.s1, maxb @ abi.s2, op @ abi.s3
				let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, res @ abi.ret0, res1 @ abi.ret1
				let t0 @ abi.t0

				if a0 == 0 then
					movi @res, ERR_INVALID
					ret
				end
				t0 = mem64[a0 + AsyncFileJob.op]
				if t0 ~= 0 then
					movi @res, ERR_BUSY
					ret
				end
				if a1 == 0 then
					movi @res, ERR_INVALID
					ret
				end
				t0 = mem8[a1]
				if t0 == 0 then
					movi @res, ERR_INVALID
					ret
				end

				frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, align 16
					job = a0
					path = a1
					maxb = a2

					a0 = KIND_READ
					a1 = maxb
					invoke _alloc_op
					if res == 0 then
						movi @res, ERR_NOMEM
						goto .done
					end
					op = res
					t0 = mem64[job + AsyncFileJob.thr_procs]
					a0 = op
					a1 = t0
					invoke _load_callbacks
					if res ~= 0 then
						job = res
						a0 = op
						invoke _free_op
						res = job
						goto .done
					end

					a0 = path
					invoke _copy_cstr
					if res == 0 then
						a0 = op
						invoke _free_op
						movi @res, ERR_NOMEM
						goto .done
					end
					mem64[op + _Op.path1] = res
					mem64[op + _Op.path1_map] = res1

					a0 = op
					invoke _spawn_op
					if res ~= 0 then
						job = res
						a0 = op
						invoke _free_op
						res = job
						goto .done
					end

					mem64[job + AsyncFileJob.op] = op
					t0 = STATE_RUNNING
					mem32[job + AsyncFileJob.state] = t0:32
					t0 = KIND_READ
					mem32[job + AsyncFileJob.kind] = t0:32
					t0 = 0
					mem64[job + AsyncFileJob.result] = t0
					mem64[job + AsyncFileJob.data] = t0
					mem64[job + AsyncFileJob.length] = t0
					mem64[job + AsyncFileJob.capacity] = t0
					res = 0
					.done:
				end
				ret
			end

		// write_start(job, path, src, len) -> 0 accepted or negative
		align 4
		write_start:
			do
				let job @ abi.s0, path @ abi.s1, src @ abi.s2, len @ abi.s3, op @ abi.s4
				let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, res @ abi.ret0, res1 @ abi.ret1
				let t0 @ abi.t0

				if a0 == 0 then
					movi @res, ERR_INVALID
					ret
				end
				t0 = mem64[a0 + AsyncFileJob.op]
				if t0 ~= 0 then
					movi @res, ERR_BUSY
					ret
				end
				if a1 == 0 then
					movi @res, ERR_INVALID
					ret
				end
				t0 = mem8[a1]
				if t0 == 0 then
					movi @res, ERR_INVALID
					ret
				end
				if a3 ~= 0 then
					if a2 == 0 then
						movi @res, ERR_INVALID
						ret
					end
				end

				frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
					job = a0
					path = a1
					src = a2
					len = a3

					a0 = KIND_WRITE
					a1 = 0
					invoke _alloc_op
					if res == 0 then
						movi @res, ERR_NOMEM
						goto .done
					end
					op = res
					t0 = mem64[job + AsyncFileJob.thr_procs]
					a0 = op
					a1 = t0
					invoke _load_callbacks
					if res ~= 0 then
						job = res
						a0 = op
						invoke _free_op
						res = job
						goto .done
					end

					a0 = path
					invoke _copy_cstr
					if res == 0 then
						a0 = op
						invoke _free_op
						movi @res, ERR_NOMEM
						goto .done
					end
					mem64[op + _Op.path1] = res
					mem64[op + _Op.path1_map] = res1

					if len ~= 0 then
						a0 = src
						a1 = len
						invoke _copy_bytes
						if res == 0 then
							a0 = op
							invoke _free_op
							movi @res, ERR_NOMEM
							goto .done
						end
						mem64[op + _Op.payload] = res
						mem64[op + _Op.payload_len] = len
						mem64[op + _Op.payload_map] = res1
					end

					a0 = op
					invoke _spawn_op
					if res ~= 0 then
						job = res
						a0 = op
						invoke _free_op
						res = job
						goto .done
					end

					mem64[job + AsyncFileJob.op] = op
					t0 = STATE_RUNNING
					mem32[job + AsyncFileJob.state] = t0:32
					t0 = KIND_WRITE
					mem32[job + AsyncFileJob.kind] = t0:32
					t0 = 0
					mem64[job + AsyncFileJob.result] = t0
					mem64[job + AsyncFileJob.data] = t0
					mem64[job + AsyncFileJob.length] = t0
					mem64[job + AsyncFileJob.capacity] = t0
					res = 0
					.done:
				end
				ret
			end

		// copy_start(job, src_path, dst_path) -> 0 accepted or negative
		align 4
		copy_start:
			do
				let job @ abi.s0, srcp @ abi.s1, dstp @ abi.s2, op @ abi.s3
				let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, res @ abi.ret0, res1 @ abi.ret1
				let t0 @ abi.t0

				if a0 == 0 then
					movi @res, ERR_INVALID
					ret
				end
				t0 = mem64[a0 + AsyncFileJob.op]
				if t0 ~= 0 then
					movi @res, ERR_BUSY
					ret
				end
				if a1 == 0 then
					movi @res, ERR_INVALID
					ret
				end
				t0 = mem8[a1]
				if t0 == 0 then
					movi @res, ERR_INVALID
					ret
				end
				if a2 == 0 then
					movi @res, ERR_INVALID
					ret
				end
				t0 = mem8[a2]
				if t0 == 0 then
					movi @res, ERR_INVALID
					ret
				end

				frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, align 16
					job = a0
					srcp = a1
					dstp = a2

					a0 = KIND_COPY
					a1 = 0
					invoke _alloc_op
					if res == 0 then
						movi @res, ERR_NOMEM
						goto .done
					end
					op = res
					t0 = mem64[job + AsyncFileJob.thr_procs]
					a0 = op
					a1 = t0
					invoke _load_callbacks
					if res ~= 0 then
						job = res
						a0 = op
						invoke _free_op
						res = job
						goto .done
					end

					a0 = srcp
					invoke _copy_cstr
					if res == 0 then
						a0 = op
						invoke _free_op
						movi @res, ERR_NOMEM
						goto .done
					end
					mem64[op + _Op.path1] = res
					mem64[op + _Op.path1_map] = res1

					a0 = dstp
					invoke _copy_cstr
					if res == 0 then
						a0 = op
						invoke _free_op
						movi @res, ERR_NOMEM
						goto .done
					end
					mem64[op + _Op.path2] = res
					mem64[op + _Op.path2_map] = res1

					a0 = op
					invoke _spawn_op
					if res ~= 0 then
						job = res
						a0 = op
						invoke _free_op
						res = job
						goto .done
					end

					mem64[job + AsyncFileJob.op] = op
					t0 = STATE_RUNNING
					mem32[job + AsyncFileJob.state] = t0:32
					t0 = KIND_COPY
					mem32[job + AsyncFileJob.kind] = t0:32
					t0 = 0
					mem64[job + AsyncFileJob.result] = t0
					mem64[job + AsyncFileJob.data] = t0
					mem64[job + AsyncFileJob.length] = t0
					mem64[job + AsyncFileJob.capacity] = t0
					res = 0
					.done:
				end
				ret
			end

		// poll(job) -> 0 running, 1 done, <0 invalid
		align 4
		poll:
			do
				let job @ abi.s0, op @ abi.s1, status @ abi.s2, res @ abi.ret0, t0 @ abi.t0
				let a0 @ abi.arg0, a1 @ abi.arg1

				if a0 == 0 then
					movi @res, ERR_INVALID
					ret
				end
				t0 = mem64[a0 + AsyncFileJob.op]
				if t0 == 0 then
					movi @res, ERR_INVALID
					ret
				end

				frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
					job = a0
					op = t0
					a0 = op
					a0 += _Op.mtx
					invoke sync.mutex_lock
					t0:32 = mem32[op + _Op.state]
					if t0:32 == 0 then
						t0 = STATE_RUNNING
						mem32[job + AsyncFileJob.state] = t0:32
						status = 0
					else
						a0 = op
						a1 = job
						invoke _snapshot_locked
						status = 1
					end
					a0 = op
					a0 += _Op.mtx
					invoke sync.mutex_unlock
					res = status
				end
				ret
			end

		// wait(job, timeout_ns) -> 1 done, 0 timeout, <0 invalid
		align 4
		wait:
			do
				let job @ abi.s0, op @ abi.s1, timeout @ abi.s2, deadline @ abi.s3, status @ abi.s4
				let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, res @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1

				if a0 == 0 then
					movi @res, ERR_INVALID
					ret
				end
				t0 = mem64[a0 + AsyncFileJob.op]
				if t0 == 0 then
					movi @res, ERR_INVALID
					ret
				end

				frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
					job = a0
					timeout = a1
					op = t0

					a0 = op
					a0 += _Op.mtx
					invoke sync.mutex_lock

					movi @t1, WAIT_FOREVER
					if timeout ~= t1 then
						if timeout ~= 0 then
							invoke tm.clock_monotonic_ns
							deadline = res
							movi @t0, WAIT_FOREVER
							t0 -= timeout
							if deadline >u t0 then
								movi @deadline, WAIT_FOREVER
							else
								deadline += timeout
							end
						else
							deadline = 0
						end
					else
						movi @deadline, WAIT_FOREVER
					end

					.wait_loop:
					t0:32 = mem32[op + _Op.state]
					if t0:32 ~= 0 then
						a0 = op
						a1 = job
						invoke _snapshot_locked
						status = 1
						goto .wait_unlock
					end

					if timeout == 0 then
						t0 = STATE_RUNNING
						mem32[job + AsyncFileJob.state] = t0:32
						status = 0
						goto .wait_unlock
					end

					movi @t0, WAIT_FOREVER
					if timeout == t0 then
						a0 = op
						a0 += _Op.cv
						a1 = op
						a1 += _Op.mtx
						invoke sync.cond_wait
						goto .wait_loop
					end

					invoke tm.clock_monotonic_ns
					if res >=u deadline then
						t0 = STATE_RUNNING
						mem32[job + AsyncFileJob.state] = t0:32
						status = 0
						goto .wait_unlock
					end
					t1 = deadline
					t1 -= res
					a0 = op
					a0 += _Op.cv
					a1 = op
					a1 += _Op.mtx
					a2 = t1
					invoke sync.cond_wait_timeout_ns
					goto .wait_loop

					.wait_unlock:
					a0 = op
					a0 += _Op.mtx
					invoke sync.mutex_unlock
					res = status
				end
				ret
			end

		// release(job) -> 0 released/abandoned, <0 invalid
		align 4
		release:
			do
				let job @ abi.s0, op @ abi.s1, spawned @ abi.s2, res @ abi.ret0, t0 @ abi.t0
				let a0 @ abi.arg0

				if a0 == 0 then
					movi @res, ERR_INVALID
					ret
				end
				t0 = mem64[a0 + AsyncFileJob.op]
				if t0 == 0 then
					movi @res, 0
					ret
				end

				frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
					job = a0
					op = t0

					a0 = op
					a0 += _Op.mtx
					invoke sync.mutex_lock
					t0:32 = mem32[op + _Op.state]
					if t0:32 == 0 then
						// Still running: abandon; worker owns all cleanup on late completion.
						t0 = 1
						mem32[op + _Op.abandoned] = t0:32
						spawned = 0
						a0 = op
						a0 += _Op.mtx
						invoke sync.mutex_unlock
						goto .clear_job
					end

					// Already done: join worker; only free after a successful join.
					spawned:32 = mem32[op + _Op.spawned]
					a0 = op
					a0 += _Op.mtx
					invoke sync.mutex_unlock

					if spawned:32 ~= 0 then
						a0 = op
						invoke _join_op
						if res <s 0 then
							// Failed join: retain live mapping, ownership, and handles.
							goto .done
						end
					end
					a0 = op
					invoke _free_op

					.clear_job:
					t0 = 0
					mem64[job + AsyncFileJob.op] = t0
					mem32[job + AsyncFileJob.state] = t0:32
					mem32[job + AsyncFileJob.kind] = t0:32
					mem64[job + AsyncFileJob.result] = t0
					mem64[job + AsyncFileJob.data] = t0
					mem64[job + AsyncFileJob.length] = t0
					mem64[job + AsyncFileJob.capacity] = t0
					res = 0
					.done:
				end
				ret
			end

		// abandon(job) -> alias of release (safe while stuck)
		align 4
		abandon:
			do
				tail_invoke release
			end

		end

		// ============================================================================
		// Composable Regions (optional convenience for executables/PE fixtures)
		// ============================================================================

		region all_text, exec, align=16
			emit_once atom.text
			emit_once osfs.text
			emit_once thr.text
			emit_once sync.text
			emit_once vm.text
			emit_once tm.text
		if_abi win64
			emit_once sync.futex_text
		end
			emit_once text
		end

		region pe_iat, align=8
		if_abi win64
			emit_once osfs.iat
			emit_once thr.iat
			emit_once sync.iat
			emit_once sync.futex_iat
			emit_once vm.iat
			emit_once tm.iat
		end
		end

		region pe_idt, align=4
		if_abi win64
			emit_once osfs.idt
			emit_once thr.idt
			emit_once sync.idt
			emit_once sync.futex_idt
			emit_once vm.idt
			emit_once tm.idt
		end
		end

		region pe_rdata, align=8
		if_abi win64
			emit_once osfs.rdata
			emit_once thr.rdata
			emit_once sync.rdata
			emit_once sync.futex_rdata
			emit_once vm.rdata
			emit_once tm.rdata
		end
		end
