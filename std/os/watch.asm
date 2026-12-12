// std/os/watch.asm — Layer 2: Unified Cross-OS File Watcher (inotify / kqueue EVFILT_VNODE / ReadDirectoryChangesW)
// Targets: `sysv_x64`, `aapcs64`, `darwin_a64`, `darwin_x64`, `win64_x64`, `win64_a64`.
// Dispatches to:
//   - Linux  (`sysv_x64`, `aapcs64`)    -> SYS_INOTIFY_INIT1 / ADD_WATCH / RM_WATCH / READ / PPOLL
//   - macOS  (`darwin_a64`, `darwin_x64`) -> SYS_KQUEUE / SYS_OPEN(O_EVTONLY) / SYS_KEVENT(EVFILT_VNODE)
//   - Win64  (`win64_x64`, `win64_a64`) -> KERNEL32.dll CreateFileA + ReadDirectoryChangesW + OVERLAPPED
// Emits 0 bytes on import, zero hidden mutable globals, pin-safe (r15 / x28), zero SIMD.
// Caller emits `watch.text` (and `watch.iat`/`watch.idt`/`watch.rdata` on Win64).
//
// Uniform Cross-OS API (all 6 targets, <= 4 GP args):
//   open(w: *Watcher, scratch: *u8, scratch_cap: usize) -> i64 (0 or -errno)
//   add(w: *Watcher, path: *const u8, mask: u32)        -> i64 (watch_id >= 0 or -errno)
//   remove(w: *Watcher, watch_id: i64)                  -> i64 (0 or -errno)
//   poll_fd(w: *const Watcher)                          -> i64 (fd/event handle or -1)
//   next_event(w: *Watcher, out: *WatchEvent, timeout_ms: i32) -> i64 (1=event, 0=timeout, <0=error)
//   close(w: *Watcher)                                  -> i64 (0 or -errno; idempotent)

module_version 1, 0, 0

// ---- Canonical Event Mask ----
WATCH_CREATE   = 1 << 0 // advise:ignore prefix-stutter
WATCH_MODIFY   = 1 << 1 // advise:ignore prefix-stutter
WATCH_RENAME   = 1 << 2 // advise:ignore prefix-stutter
WATCH_REMOVE   = 1 << 3 // advise:ignore prefix-stutter
WATCH_OVERFLOW = 1 << 4 // advise:ignore prefix-stutter

MIN_SCRATCH_BYTES = 4096
MAX_NAME_BYTES    = 256

// Canonical 280-byte file watch event (identical layout across all 6 ABIs).
// `name` is always NUL-terminated UTF-8 with byte length `name_len` (0 when unavailable, e.g. Darwin vnode).
struct WatchEvent, layout=c
	watch_id: i64
	mask:     u32
	name_len: u32
	cookie:   u32
	_pad:     u32
	name:     u8[256]
end
assert WatchEvent.SIZE == 280
assert WatchEvent.watch_id == 0
assert WatchEvent.mask == 8
assert WatchEvent.name_len == 12
assert WatchEvent.cookie == 16
assert WatchEvent.name == 24

// Caller-owned 64-byte watcher state (0 hidden globals on all 6 ABIs).
struct Watcher, layout=c
	handle:      i64
	scratch:     u64
	scratch_cap: u64
	buf_pos:     u64
	buf_len:     u64
	aux0:        u64
	aux1:        u64
	aux2:        u64
end
assert Watcher.SIZE == 64
assert Watcher.handle == 0
assert Watcher.scratch == 8
assert Watcher.scratch_cap == 16
assert Watcher.buf_pos == 24
assert Watcher.buf_len == 32
assert Watcher.aux0 == 40
assert Watcher.aux1 == 48
assert Watcher.aux2 == 56

if_abi linux
	import "../abi/linux.asm" as sys

	// ---- Public Contracts (Hydro FFI annotations declared once) ----

	// hydro: function open(w: *Watcher, scratch: *u8, scratch_cap: usize): i64
	contract open
		inputs    abi.arg0, abi.arg1, abi.arg2
		outputs   abi.ret0
		clobbers  abi.arg0, abi.t0, abi.syscall_clobbers, flags
		stack_max 32
		stack_net 0
	end

	// hydro: function add(w: *Watcher, path: *const u8, mask: u32): i64
	contract add
		inputs    abi.arg0, abi.arg1, abi.arg2
		outputs   abi.ret0
		clobbers  abi.arg0, abi.arg2, abi.t0, abi.t1, abi.syscall_clobbers, flags
		stack_max 0
		stack_net 0
	end

	// hydro: function remove(w: *Watcher, watch_id: i64): i64
	contract remove
		inputs    abi.arg0, abi.arg1
		outputs   abi.ret0
		clobbers  abi.arg0, abi.t0, abi.syscall_clobbers, flags
		stack_max 0
		stack_net 0
	end

	// hydro: function poll_fd(w: *const Watcher): i64
	contract poll_fd
		inputs    abi.arg0
		outputs   abi.ret0
		clobbers  flags
		stack_max 0
		stack_net 0
	end

	// hydro: function next_event(w: *Watcher, out: *WatchEvent, timeout_ms: i32): i64
	contract next_event
		inputs    abi.arg0, abi.arg1, abi.arg2
		outputs   abi.ret0
		clobbers  abi.volatile_gp, flags
		stack_max 128
		stack_net 0
	end

	// hydro: function close(w: *Watcher): i64
	contract close
		inputs    abi.arg0
		outputs   abi.ret0
		clobbers  abi.arg0, abi.t0, abi.t1, abi.syscall_clobbers, flags
		stack_max 0
		stack_net 0
	end

	region text, align=16

	// open(w: *Watcher, scratch: *u8, scratch_cap: usize) -> 0 or -errno
	align 4
	open:
		do
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
			let res @ abi.ret0, t0 @ abi.t0
			let s_w @ abi.s0, s_buf @ abi.s1, s_cap @ abi.s2

			if a0 == 0 then
				res = -sys.EINVAL
				ret
			end
			if a1 == 0 then
				res = -sys.EINVAL
				ret
			end
			movi @t0, MIN_SCRATCH_BYTES
			if a2 <u t0 then
				res = -sys.EINVAL
				ret
			end

			frame save abi.s0, abi.s1, abi.s2, align 16
				s_w = a0
				s_buf = a1
				s_cap = a2

				movi @a0, sys.IN_NONBLOCK | sys.IN_CLOEXEC
				sys_trap sys.SYS_INOTIFY_INIT1
				if res <s 0 then
					t0 = -1
					mem64[s_w + Watcher.handle] = t0
				else
					mem64[s_w + Watcher.handle] = res
					mem64[s_w + Watcher.scratch] = s_buf
					mem64[s_w + Watcher.scratch_cap] = s_cap
					t0 = 0
					mem64[s_w + Watcher.buf_pos] = t0
					mem64[s_w + Watcher.buf_len] = t0
					mem64[s_w + Watcher.aux0] = t0
					mem64[s_w + Watcher.aux1] = t0
					mem64[s_w + Watcher.aux2] = t0
					res = 0
				end
			end
			ret
		end

	// add(w: *Watcher, path: *const u8, mask: u32) -> watch_id >= 0 or -errno
	align 4
	add:
		do
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
			let res @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1

			if a0 == 0 then
				res = -sys.EINVAL
				ret
			end
			if a1 == 0 then
				res = -sys.EINVAL
				ret
			end
			t0 = mem64[a0 + Watcher.handle]
			if t0 <s 0 then
				res = -sys.EBADF
				ret
			end

			t1 = 0
			a0 = a2
			a0 &= WATCH_CREATE
			if a0 ~= 0 then
				t1 |= sys.IN_CREATE
			end
			a0 = a2
			a0 &= WATCH_MODIFY
			if a0 ~= 0 then
				t1 |= sys.IN_MODIFY
			end
			a0 = a2
			a0 &= WATCH_RENAME
			if a0 ~= 0 then
				movi @a0, sys.IN_MOVED_FROM | sys.IN_MOVED_TO | sys.IN_MOVE_SELF
				t1 |= a0
			end
			a0 = a2
			a0 &= WATCH_REMOVE
			if a0 ~= 0 then
				t1 |= sys.IN_DELETE | sys.IN_DELETE_SELF
			end

			if t1 == 0 then
				res = -sys.EINVAL
				ret
			end

			a0 = t0
			a2 = t1
			sys_trap sys.SYS_INOTIFY_ADD_WATCH
			ret
		end

	// remove(w: *Watcher, watch_id: i64) -> 0 or -errno
	align 4
	remove:
		do
			let a0 @ abi.arg0, a1 @ abi.arg1
			let res @ abi.ret0, t0 @ abi.t0

			if a0 == 0 then
				res = -sys.EINVAL
				ret
			end
			if a1 <s 0 then
				res = -sys.EINVAL
				ret
			end
			t0 = mem64[a0 + Watcher.handle]
			if t0 <s 0 then
				res = -sys.EBADF
				ret
			end
			a0 = t0
			sys_trap sys.SYS_INOTIFY_RM_WATCH
			ret
		end

	// poll_fd(w: *const Watcher) -> fd >= 0 or -1
	align 4
	poll_fd:
		do
			let a0 @ abi.arg0, res @ abi.ret0

			if a0 == 0 then
				res = -1
				ret
			end
			res = mem64[a0 + Watcher.handle]
			ret
		end

	// next_event(w: *Watcher, out: *WatchEvent, timeout_ms: i32) -> 1 (event), 0 (timeout), <0 (-errno)
	align 4
	next_event:
		do
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
			let a3 @ abi.arg3, a4 @ abi.arg4
			let res @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
			let s_w @ abi.s0, s_out @ abi.s1, s_to @ abi.s2, s_fd @ abi.s3, s_ptr @ abi.s4

			if a0 == 0 then
				res = -sys.EINVAL
				ret
			end
			if a1 == 0 then
				res = -sys.EINVAL
				ret
			end
			t0 = mem64[a0 + Watcher.handle]
			if t0 <s 0 then
				res = -sys.EBADF
				ret
			end
			a2 = sext32(a2)

			frame save abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(pfd: sys.PollFd, ts: sys.Timespec), align 16
				s_w = a0
				s_out = a1
				s_to = a2
				s_fd = t0

				.lin_try_buf:
				t0 = mem64[s_w + Watcher.buf_pos]
				t1 = mem64[s_w + Watcher.buf_len]
				a0 = t0
				a0 += sys.InotifyEvent.SIZE
				if a0 <=u t1 then
					s_ptr = mem64[s_w + Watcher.scratch]
					s_ptr += t0

					// Bounds-check event.len against remaining bytes in scratch buffer
					a2 = t1
					a2 -= a0
					a1:32 = mem32[s_ptr + sys.InotifyEvent.len]
					if a1 >u a2 then
						mem64[s_w + Watcher.buf_pos] = t1
						goto .lin_try_buf
					end
					a0 += a1
					mem64[s_w + Watcher.buf_pos] = a0

					// Translate inotify mask -> canonical WATCH_* mask
					a2:32 = mem32[s_ptr + sys.InotifyEvent.mask]
					a3 = 0
					t0 = a2
					t0 &= sys.IN_CREATE
					if t0 ~= 0 then
						a3 |= WATCH_CREATE
					end
					t0 = a2
					t0 &= sys.IN_MODIFY
					if t0 ~= 0 then
						a3 |= WATCH_MODIFY
					end
					t0 = a2
					movi @t1, sys.IN_MOVED_FROM | sys.IN_MOVED_TO | sys.IN_MOVE_SELF
					t0 &= t1
					if t0 ~= 0 then
						a3 |= WATCH_RENAME
					end
					t0 = a2
					t0 &= sys.IN_DELETE | sys.IN_DELETE_SELF
					if t0 ~= 0 then
						a3 |= WATCH_REMOVE
					end
					t0 = a2
					t0 &= sys.IN_Q_OVERFLOW
					if t0 ~= 0 then
						a3 |= WATCH_OVERFLOW
					end

					// Skip kernel-only notifications (e.g. IN_IGNORED)
					if a3 == 0 then
						goto .lin_try_buf
					end

					// Fill WatchEvent header
					t0:32 = mem32[s_ptr + sys.InotifyEvent.wd]
					t0 = sext32(t0)
					mem64[s_out + WatchEvent.watch_id] = t0
					mem32[s_out + WatchEvent.mask] = a3:32
					t0:32 = mem32[s_ptr + sys.InotifyEvent.cookie]
					mem32[s_out + WatchEvent.cookie] = t0:32
					t0 = 0
					mem32[s_out + WatchEvent._pad] = t0:32

					// Copy NUL-terminated name into out.name (clamped to MAX_NAME_BYTES - 1)
					a0 = a1
					t0 = MAX_NAME_BYTES - 1
					if a0 >u t0 then
						a0 = t0
					end
					a2 = s_ptr
					a2 += sys.InotifyEvent.SIZE
					a3 = s_out
					a3 += WatchEvent.name
					a4 = 0
					while a4 <u a0 do
						t0 = mem8[a2 + a4]
						if t0 == 0 then
							break
						end
						mem8[a3 + a4] = t0
						a4 += 1
					end
					t0 = 0
					mem8[a3 + a4] = t0
					mem32[s_out + WatchEvent.name_len] = a4:32

					res = 1
					goto .lin_ret
				end

				// Scratch buffer drained; attempt non-blocking SYS_READ
				t0 = 0
				mem64[s_w + Watcher.buf_pos] = t0
				mem64[s_w + Watcher.buf_len] = t0

				.lin_read:
				a0 = s_fd
				a1 = mem64[s_w + Watcher.scratch]
				a2 = mem64[s_w + Watcher.scratch_cap]
				sys_trap sys.SYS_READ
				if res >s 0 then
					t0 = 0
					mem64[s_w + Watcher.buf_pos] = t0
					mem64[s_w + Watcher.buf_len] = res
					goto .lin_try_buf
				end
				if res == 0 then
					goto .lin_ret
				end
				t0 = -sys.EINTR
				if res == t0 then
					goto .lin_read
				end
				t0 = -sys.EAGAIN
				if res ~= t0 then
					goto .lin_ret
				end

				// EAGAIN: return 0 immediately if timeout_ms == 0
				if s_to == 0 then
					res = 0
					goto .lin_ret
				end

				// Wait via SYS_PPOLL(&pfd, 1, ts_ptr, NULL, 8)
				mem32[stack + frame.pfd + sys.PollFd.fd] = s_fd:32
				t0 = sys.POLLIN
				mem16[stack + frame.pfd + sys.PollFd.events] = t0
				t0 = 0
				mem16[stack + frame.pfd + sys.PollFd.revents] = t0

				if s_to <s 0 then
					a2 = 0
				else
					// Convert s_to (ms > 0) -> Timespec { tv_sec, tv_nsec }
					if_arch aarch64
						mov x9, 1000
						udiv x10, @s_to, x9
						msub x11, x10, x9, @s_to
						movz x9, 0x4240
						movk x9, 0x000f, lsl 16
						mul x11, x11, x9
						str x10, [sp, frame.ts + sys.Timespec.tv_sec]
						str x11, [sp, frame.ts + sys.Timespec.tv_nsec]
					elseif_arch x86
						mov rax, @s_to
						xor edx, edx
						mov ecx, 1000
						div rcx
						mov [rsp + frame.ts + sys.Timespec.tv_sec], rax
						imul rdx, rdx, 1000000
						mov [rsp + frame.ts + sys.Timespec.tv_nsec], rdx
					end
					addr_stack @a2, frame.ts
				end

				s_ptr = a2
				.lin_ppoll:
				addr_stack @a0, frame.pfd
				a1 = 1
				a2 = s_ptr
				a3 = 0
				a4 = 8
				if_arch x86
					xor r10d, r10d
				elseif_arch aarch64
				end
				sys_trap sys.SYS_PPOLL
				t0 = -sys.EINTR
				if res == t0 then
					goto .lin_ppoll
				end
				if res <=s 0 then
					goto .lin_ret
				end
				// Descriptor became readable; read once without blocking again
				s_to = 0
				goto .lin_read

				.lin_ret:
			end
			ret
		end

	// close(w: *Watcher) -> 0 or -errno (idempotent)
	align 4
	close:
		do
			let a0 @ abi.arg0, res @ abi.ret0, fd @ abi.t0, z @ abi.t1

			if a0 == 0 then
				res = -sys.EINVAL
				ret
			end
			fd = mem64[a0 + Watcher.handle]
			if fd <s 0 then
				res = 0
				ret
			end
			z = -1
			mem64[a0 + Watcher.handle] = z
			z = 0
			mem64[a0 + Watcher.buf_pos] = z
			mem64[a0 + Watcher.buf_len] = z
			a0 = fd
			sys_trap sys.SYS_CLOSE
			ret
		end

	end

elseif_abi darwin
	import "../abi/darwin.asm" as dar

	_DAR_ENOENT = 2
	_DAR_EBADF  = 9

	// ---- Public Contracts ----

	contract open
		inputs    abi.arg0, abi.arg1, abi.arg2
		outputs   abi.ret0
		clobbers  abi.volatile_gp, flags
		stack_max 48
		stack_net 0
	end

	contract add
		inputs    abi.arg0, abi.arg1, abi.arg2
		outputs   abi.ret0
		clobbers  abi.volatile_gp, flags
		stack_max 96
		stack_net 0
	end

	contract remove
		inputs    abi.arg0, abi.arg1
		outputs   abi.ret0
		clobbers  abi.volatile_gp, flags
		stack_max 96
		stack_net 0
	end

	contract poll_fd
		inputs    abi.arg0
		outputs   abi.ret0
		clobbers  flags
		stack_max 0
		stack_net 0
	end

	contract next_event
		inputs    abi.arg0, abi.arg1, abi.arg2
		outputs   abi.ret0
		clobbers  abi.volatile_gp, flags
		stack_max 128
		stack_net 0
	end

	contract close
		inputs    abi.arg0
		outputs   abi.ret0
		clobbers  abi.volatile_gp, flags
		stack_max 48
		stack_net 0
	end

	region text, align=16

	// open(w: *Watcher, scratch: *u8, scratch_cap: usize) -> 0 or -errno
	align 4
	open:
		do
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
			let res @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
			let s_w @ abi.s0, s_buf @ abi.s1, s_cap @ abi.s2

			if a0 == 0 then
				res = -dar.EINVAL
				ret
			end
			if a1 == 0 then
				res = -dar.EINVAL
				ret
			end
			movi @t0, MIN_SCRATCH_BYTES
			if a2 <u t0 then
				res = -dar.EINVAL
				ret
			end

			frame save abi.s0, abi.s1, abi.s2, align 16
				s_w = a0
				s_buf = a1
				s_cap = a2

				if_arch aarch64
					mov x16, dar.SYS_KQUEUE
					svc 0x80
					b.cc .dar_open_ok
					neg x0, x0
					.dar_open_ok:
				elseif_arch x86_64
					mov eax, 0x2000000 | dar.SYS_KQUEUE
					syscall
					jnc .dar_open_ok
					neg rax
					.dar_open_ok:
				end

				if res <s 0 then
					t0 = -1
					mem64[s_w + Watcher.handle] = t0
				else
					mem64[s_w + Watcher.handle] = res
					mem64[s_w + Watcher.scratch] = s_buf
					mem64[s_w + Watcher.scratch_cap] = s_cap
					t0 = s_cap
					t0 >>= 3
					mem64[s_w + Watcher.buf_pos] = t0
					t1 = 0
					mem64[s_w + Watcher.buf_len] = t1
					mem64[s_w + Watcher.aux0] = t1
					mem64[s_w + Watcher.aux1] = t1
					mem64[s_w + Watcher.aux2] = t1

					// Initialize all vnode fd slots to -1
					a0 = 0
					t1 = -1
					while a0 <u t0 do
						mem64[s_buf + a0 * 8] = t1
						a0 += 1
					end
					res = 0
				end
			end
			ret
		end

	// add(w: *Watcher, path: *const u8, mask: u32) -> watch_id >= 0 or -errno
	align 4
	add:
		do
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
			let a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
			let res @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
			let s_w @ abi.s0, s_slot @ abi.s1, s_fflags @ abi.s2, s_vfd @ abi.s3, s_kq @ abi.s4

			if a0 == 0 then
				res = -dar.EINVAL
				ret
			end
			if a1 == 0 then
				res = -dar.EINVAL
				ret
			end
			t0 = mem64[a0 + Watcher.handle]
			if t0 <s 0 then
				res = -_DAR_EBADF
				ret
			end

			// Translate canonical mask -> Darwin NOTE_* fflags
			t1 = 0
			a3 = a2
			a3 &= WATCH_CREATE
			if a3 ~= 0 then
				movi @a3, dar.NOTE_WRITE | dar.NOTE_LINK
				t1 |= a3
			end
			a3 = a2
			a3 &= WATCH_MODIFY
			if a3 ~= 0 then
				movi @a3, dar.NOTE_WRITE | dar.NOTE_EXTEND | dar.NOTE_ATTRIB
				t1 |= a3
			end
			a3 = a2
			a3 &= WATCH_RENAME
			if a3 ~= 0 then
				t1 |= dar.NOTE_RENAME
			end
			a3 = a2
			a3 &= WATCH_REMOVE
			if a3 ~= 0 then
				movi @a3, dar.NOTE_DELETE | dar.NOTE_REVOKE
				t1 |= a3
			end
			if t1 == 0 then
				res = -dar.EINVAL
				ret
			end

			frame save abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(kev: dar.Kevent), align 16
				s_w = a0
				s_kq = t0
				s_fflags = t1

				// Find free slot in scratch table
				a3 = mem64[s_w + Watcher.scratch]
				a4 = mem64[s_w + Watcher.buf_pos]
				s_slot = 0
				while s_slot <u a4 do
					t0 = mem64[a3 + s_slot * 8]
					if t0 <s 0 then
						break
					end
					s_slot += 1
				end
				if s_slot >=u a4 then
					res = -dar.ENOSPC
					goto .dar_add_ret
				end

				// Open target vnode with O_EVTONLY | O_CLOEXEC
				a0 = a1
				movi @a1, dar.O_EVTONLY | dar.O_CLOEXEC
				a2 = 0
				if_arch aarch64
					mov x16, dar.SYS_OPEN
					svc 0x80
					b.cc .dar_open_v_ok
					neg x0, x0
					.dar_open_v_ok:
				elseif_arch x86_64
					mov eax, 0x2000000 | dar.SYS_OPEN
					syscall
					jnc .dar_open_v_ok
					neg rax
					.dar_open_v_ok:
				end
				if res <s 0 then
					goto .dar_add_ret
				end
				s_vfd = res

				// Populate Kevent for EVFILT_VNODE
				mem64[stack + frame.kev + dar.Kevent.ident] = s_vfd
				t0 = dar.EVFILT_VNODE
				mem16[stack + frame.kev + dar.Kevent.filter] = t0
				t0 = dar.EV_ADD | dar.EV_ENABLE | dar.EV_CLEAR
				mem16[stack + frame.kev + dar.Kevent.flags] = t0
				mem32[stack + frame.kev + dar.Kevent.fflags] = s_fflags:32
				t0 = 0
				mem64[stack + frame.kev + dar.Kevent.data] = t0
				mem64[stack + frame.kev + dar.Kevent.udata] = s_slot

				a0 = s_kq
				addr_stack @a1, frame.kev
				a2 = 1
				a3 = 0
				a4 = 0
				a5 = 0
				if_arch aarch64
					mov x16, dar.SYS_KEVENT
					svc 0x80
					b.cc .dar_kev_add_ok
					neg x0, x0
					.dar_kev_add_ok:
				elseif_arch x86_64
					xor r10d, r10d
					mov eax, 0x2000000 | dar.SYS_KEVENT
					syscall
					jnc .dar_kev_add_ok
					neg rax
					.dar_kev_add_ok:
				end

				if res <s 0 then
					s_fflags = res
					a0 = s_vfd
					if_arch aarch64
						mov x16, dar.SYS_CLOSE
						svc 0x80
					elseif_arch x86_64
						mov eax, 0x2000000 | dar.SYS_CLOSE
						syscall
					end
					res = s_fflags
					goto .dar_add_ret
				end

				a3 = mem64[s_w + Watcher.scratch]
				mem64[a3 + s_slot * 8] = s_vfd
				res = s_slot

				.dar_add_ret:
			end
			ret
		end

	// remove(w: *Watcher, watch_id: i64) -> 0 or -errno
	align 4
	remove:
		do
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
			let a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
			let res @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
			let s_kq @ abi.s0, s_vfd @ abi.s1

			if a0 == 0 then
				res = -dar.EINVAL
				ret
			end
			if a1 <s 0 then
				res = -dar.EINVAL
				ret
			end
			t0 = mem64[a0 + Watcher.handle]
			if t0 <s 0 then
				res = -_DAR_EBADF
				ret
			end
			t1 = mem64[a0 + Watcher.buf_pos]
			if a1 >=u t1 then
				res = -dar.EINVAL
				ret
			end

			a2 = mem64[a0 + Watcher.scratch]
			a3 = mem64[a2 + a1 * 8]
			if a3 <s 0 then
				res = -_DAR_ENOENT
				ret
			end
			t1 = -1
			mem64[a2 + a1 * 8] = t1

			frame save abi.s0, abi.s1, locals(kev: dar.Kevent), align 16
				s_kq = t0
				s_vfd = a3

				mem64[stack + frame.kev + dar.Kevent.ident] = s_vfd
				t0 = dar.EVFILT_VNODE
				mem16[stack + frame.kev + dar.Kevent.filter] = t0
				t0 = dar.EV_DELETE
				mem16[stack + frame.kev + dar.Kevent.flags] = t0
				t0 = 0
				mem32[stack + frame.kev + dar.Kevent.fflags] = t0:32
				mem64[stack + frame.kev + dar.Kevent.data] = t0
				mem64[stack + frame.kev + dar.Kevent.udata] = t0

				a0 = s_kq
				addr_stack @a1, frame.kev
				a2 = 1
				a3 = 0
				a4 = 0
				a5 = 0
				if_arch aarch64
					mov x16, dar.SYS_KEVENT
					svc 0x80
				elseif_arch x86_64
					xor r10d, r10d
					mov eax, 0x2000000 | dar.SYS_KEVENT
					syscall
				end

				a0 = s_vfd
				if_arch aarch64
					mov x16, dar.SYS_CLOSE
					svc 0x80
					b.cc .dar_rm_ok
					neg x0, x0
					.dar_rm_ok:
				elseif_arch x86_64
					mov eax, 0x2000000 | dar.SYS_CLOSE
					syscall
					jnc .dar_rm_ok
					neg rax
					.dar_rm_ok:
				end
			end
			ret
		end

	// poll_fd(w: *const Watcher) -> kq_fd >= 0 or -1
	align 4
	poll_fd:
		do
			let a0 @ abi.arg0, res @ abi.ret0

			if a0 == 0 then
				res = -1
				ret
			end
			res = mem64[a0 + Watcher.handle]
			ret
		end

	// next_event(w: *Watcher, out: *WatchEvent, timeout_ms: i32) -> 1 (event), 0 (timeout), <0 (-errno)
	align 4
	next_event:
		do
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
			let a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
			let res @ abi.ret0, t0 @ abi.t0
			let s_kq @ abi.s0, s_out @ abi.s1, s_ts @ abi.s2

			if a0 == 0 then
				res = -dar.EINVAL
				ret
			end
			if a1 == 0 then
				res = -dar.EINVAL
				ret
			end
			t0 = mem64[a0 + Watcher.handle]
			if t0 <s 0 then
				res = -_DAR_EBADF
				ret
			end
			a2 = sext32(a2)

			frame save abi.s0, abi.s1, abi.s2, locals(kev: dar.Kevent, ts: dar.Timespec), align 16
				s_kq = t0
				s_out = a1

				if a2 <s 0 then
					s_ts = 0
				else
					if_arch aarch64
						mov x9, 1000
						udiv x10, @a2, x9
						msub x11, x10, x9, @a2
						movz x9, 0x4240
						movk x9, 0x000f, lsl 16
						mul x11, x11, x9
						str x10, [sp, frame.ts + dar.Timespec.tv_sec]
						str x11, [sp, frame.ts + dar.Timespec.tv_nsec]
					elseif_arch x86_64
						mov rax, @a2
						xor edx, edx
						mov ecx, 1000
						div rcx
						mov [rsp + frame.ts + dar.Timespec.tv_sec], rax
						imul rdx, rdx, 1000000
						mov [rsp + frame.ts + dar.Timespec.tv_nsec], rdx
					end
					addr_stack @s_ts, frame.ts
				end

				.dar_kevent_retry:
				a0 = s_kq
				a1 = 0
				a2 = 0
				addr_stack @a3, frame.kev
				a4 = 1
				a5 = s_ts
				if_arch aarch64
					mov x16, dar.SYS_KEVENT
					svc 0x80
					b.cc .dar_ev_ok
					neg x0, x0
					.dar_ev_ok:
				elseif_arch x86_64
					mov r10, @a3
					mov eax, 0x2000000 | dar.SYS_KEVENT
					syscall
					jnc .dar_ev_ok
					neg rax
					.dar_ev_ok:
				end

				t0 = -dar.EINTR
				if res == t0 then
					goto .dar_kevent_retry
				end
				if res <=s 0 then
					goto .dar_next_ret
				end

				// Translate kevent.fflags -> canonical WATCH_* mask
				a0:32 = mem32[stack + frame.kev + dar.Kevent.fflags]
				a1 = 0
				t0 = a0
				t0 &= dar.NOTE_LINK
				if t0 ~= 0 then
					a1 |= WATCH_CREATE
				end
				t0 = a0
				t0 &= dar.NOTE_WRITE | dar.NOTE_EXTEND | dar.NOTE_ATTRIB
				if t0 ~= 0 then
					a1 |= WATCH_MODIFY
				end
				t0 = a0
				t0 &= dar.NOTE_RENAME
				if t0 ~= 0 then
					a1 |= WATCH_RENAME
				end
				t0 = a0
				movi @a2, dar.NOTE_DELETE | dar.NOTE_REVOKE
				t0 &= a2
				if t0 ~= 0 then
					a1 |= WATCH_REMOVE
				end
				if a1 == 0 then
					a1 = WATCH_MODIFY
				end

				t0 = mem64[stack + frame.kev + dar.Kevent.udata]
				mem64[s_out + WatchEvent.watch_id] = t0
				mem32[s_out + WatchEvent.mask] = a1:32
				t0 = 0
				mem32[s_out + WatchEvent.name_len] = t0:32
				mem32[s_out + WatchEvent.cookie] = t0:32
				mem32[s_out + WatchEvent._pad] = t0:32
				mem8[s_out + WatchEvent.name] = t0
				res = 1

				.dar_next_ret:
			end
			ret
		end

	// close(w: *Watcher) -> 0 or -errno (idempotent)
	align 4
	close:
		do
			let a0 @ abi.arg0, res @ abi.ret0, t0 @ abi.t0
			let s_kq @ abi.s0, s_buf @ abi.s1, s_cnt @ abi.s2, s_i @ abi.s3

			if a0 == 0 then
				res = -dar.EINVAL
				ret
			end
			t0 = mem64[a0 + Watcher.handle]
			if t0 <s 0 then
				res = 0
				ret
			end

			frame save abi.s0, abi.s1, abi.s2, abi.s3, align 16
				s_kq = t0
				t0 = -1
				mem64[a0 + Watcher.handle] = t0
				s_buf = mem64[a0 + Watcher.scratch]
				s_cnt = mem64[a0 + Watcher.buf_pos]
				s_i = 0

				while s_i <u s_cnt do
					a0 = mem64[s_buf + s_i * 8]
					if a0 >=s 0 then
						t0 = -1
						mem64[s_buf + s_i * 8] = t0
						if_arch aarch64
							mov x16, dar.SYS_CLOSE
							svc 0x80
						elseif_arch x86_64
							mov eax, 0x2000000 | dar.SYS_CLOSE
							syscall
						end
					end
					s_i += 1
				end

				a0 = s_kq
				if_arch aarch64
					mov x16, dar.SYS_CLOSE
					svc 0x80
					b.cc .dar_cl_ok
					neg x0, x0
					.dar_cl_ok:
				elseif_arch x86_64
					mov eax, 0x2000000 | dar.SYS_CLOSE
					syscall
					jnc .dar_cl_ok
					neg rax
					.dar_cl_ok:
				end
			end
			ret
		end

	end

elseif_abi win64
	import "../abi/win32.asm" as w32

	_W_ENOENT     = 2
	_W_EBADF      = 9
	_W_EBUSY      = 16
	_W_EINVAL     = 22
	_W_NOTIFY_OFF = 64

	// ---- Win32 IAT Callback Contracts ----

	contract iat_CreateFileA
		callback
			inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
			outputs   abi.ret0
			clobbers  abi.volatile, flags
			stack_max 0
			stack_net 0
		end

		contract iat_CreateEventA
			callback
				inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
				outputs   abi.ret0
				clobbers  abi.volatile, flags
				stack_max 0
				stack_net 0
			end

			contract iat_ReadDirectoryChangesW
				callback
					inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
					outputs   abi.ret0
					clobbers  abi.volatile, flags
					stack_max 0
					stack_net 0
				end

				contract iat_WaitForSingleObject
					callback
						inputs    abi.arg0, abi.arg1
						outputs   abi.ret0
						clobbers  abi.volatile, flags
						stack_max 0
						stack_net 0
					end

					contract iat_GetOverlappedResult
						callback
							inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
							outputs   abi.ret0
							clobbers  abi.volatile, flags
							stack_max 0
							stack_net 0
						end

						contract iat_CancelIoEx
							callback
								inputs    abi.arg0, abi.arg1
								outputs   abi.ret0
								clobbers  abi.volatile, flags
								stack_max 0
								stack_net 0
							end

							contract iat_CloseHandle
								callback
									inputs    abi.arg0
									outputs   abi.ret0
									clobbers  abi.volatile, flags
									stack_max 0
									stack_net 0
								end

								contract iat_GetLastError
									callback
										inputs    none
										outputs   abi.ret0
										clobbers  abi.volatile, flags
										stack_max 0
										stack_net 0
									end

									// ---- Internal Helper Contracts ----

									contract _win_arm
										inputs    abi.arg0
										outputs   abi.ret0
										clobbers  abi.volatile, abi.lr, flags
										stack_max 112
										stack_net 0
									end

									contract _utf16le_to_utf8
										inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
										outputs   abi.ret0
										clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.t0, abi.t1, flags
										stack_max 48
										stack_net 0
									end

									// ---- Public Contracts ----

									contract open
										inputs    abi.arg0, abi.arg1, abi.arg2
										outputs   abi.ret0
										clobbers  abi.volatile, abi.lr, flags
										stack_max 96
										stack_net 0
									end

									contract add
										inputs    abi.arg0, abi.arg1, abi.arg2
										outputs   abi.ret0
										clobbers  abi.volatile, abi.lr, flags
										stack_max 256
										stack_net 0
									end

									contract remove
										inputs    abi.arg0, abi.arg1
										outputs   abi.ret0
										clobbers  abi.volatile, abi.lr, flags
										stack_max 96
										stack_net 0
									end

									contract poll_fd
										inputs    abi.arg0
										outputs   abi.ret0
										clobbers  flags
										stack_max 0
										stack_net 0
									end

									contract next_event
										inputs    abi.arg0, abi.arg1, abi.arg2
										outputs   abi.ret0
										clobbers  abi.volatile, abi.lr, flags
										stack_max 256
										stack_net 0
									end

									contract close
										inputs    abi.arg0
										outputs   abi.ret0
										clobbers  abi.volatile, abi.lr, flags
										stack_max 96
										stack_net 0
									end

									region text, align=16

									// _win_arm(w: *Watcher) -> 0 on armed/pending, -1 on error
									align 4
									_win_arm:
										do
											let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
											let res @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
											let s_w @ abi.s0, s_ov @ abi.s1

											frame save abi.lr, abi.s0, abi.s1, outargs 64, align 16
												s_w = a0
												s_ov = mem64[s_w + Watcher.scratch]

												// Zero OVERLAPPED header and bind hEvent
												t0 = 0
												mem64[s_ov + w32.Overlapped.internal] = t0
												mem64[s_ov + w32.Overlapped.internal_high] = t0
												mem64[s_ov + w32.Overlapped.offset] = t0
												t0 = mem64[s_w + Watcher.handle]
												mem64[s_ov + w32.Overlapped.h_event] = t0

												// ReadDirectoryChangesW(hDir, buf, len, FALSE, filter, NULL, ov, NULL)
												a0 = mem64[s_w + Watcher.aux0]
												a1 = s_ov
												a1 += _W_NOTIFY_OFF
												a2 = mem64[s_w + Watcher.scratch_cap]
												a2 -= _W_NOTIFY_OFF
												a3 = 0
												t0 = mem64[s_w + Watcher.aux1]
												if_arch aarch64
													mov w4, @t0:32
													mov x5, 0
													mov x6, @s_ov
													mov x7, 0
												elseif_arch x86_64
													mov [rsp + 32], @t0:32
													mov qword [rsp + 40], 0
													mov [rsp + 48], @s_ov
													mov qword [rsp + 56], 0
												end
												addr.near @t1, iat_ReadDirectoryChangesW
												t1 = mem64[t1]
												invoke_ind @t1 // advise:contract iat_ReadDirectoryChangesW

												t0:32 = res:32
												if t0 ~= 0 then
													t1 = 1
													mem64[s_w + Watcher.aux2] = t1
													res = 0
												else
													addr.near @t1, iat_GetLastError
													t1 = mem64[t1]
													invoke_ind @t1 // advise:contract iat_GetLastError
													t0:32 = res:32
													movi @t1, w32.ERROR_IO_PENDING
													if t0 == t1 then
														t1 = 1
														mem64[s_w + Watcher.aux2] = t1
														res = 0
													else
														t1 = 0
														mem64[s_w + Watcher.aux2] = t1
														res = -1
													end
												end
											end
											ret
										end

									// _utf16le_to_utf8(src_u16: *const u8, src_bytes: u64, dst: *u8, dst_cap: u64) -> utf8_len
									align 4
									_utf16le_to_utf8:
										do
											let src @ abi.arg0, src_len @ abi.arg1, dst @ abi.arg2, cap @ abi.arg3
											let res @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
											let s_pos @ abi.s0, s_out @ abi.s1, s_lim @ abi.s2, s_cp @ abi.s3, s_end @ abi.s4

											if cap == 0 then
												res = 0
												ret
											end

											frame save abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
												s_pos = 0
												s_out = 0
												s_lim = cap
												s_lim -= 1
												s_end = src_len
												s_end &= -2

												while s_pos <u s_end do
													s_cp = mem16[src + s_pos]
													s_pos += 2

													// Handle UTF-16 surrogate pair (0xD800..0xDBFF + 0xDC00..0xDFFF)
													movi @t0, 0xD800
													movi @t1, 0xDBFF
													if s_cp >=u t0 then
														if s_cp <=u t1 then
															if s_pos <u s_end then
																t0 = mem16[src + s_pos]
																movi @t1, 0xDC00
																if t0 >=u t1 then
																	movi @t1, 0xDFFF
																	if t0 <=u t1 then
																		s_pos += 2
																		movi @t1, 0xD800
																		s_cp -= t1
																		s_cp <<= 10
																		movi @t1, 0xDC00
																		t0 -= t1
																		s_cp |= t0
																		movi @t1, 0x10000
																		s_cp += t1
																	end
																end
															end
														end
													end

													// Encode code point s_cp to UTF-8
													if s_cp <u 0x80 then
														if s_out >=u s_lim then
															break
														end
														mem8[dst] = s_cp
														dst += 1
														s_out += 1
													elseif s_cp <u 0x800 then
														t0 = s_out
														t0 += 2
														if t0 >u s_lim then
															break
														end
														t0 = s_cp
														t0 >>= 6
														t0 |= 0xC0
														mem8[dst] = t0
														dst += 1
														t0 = s_cp
														t0 &= 0x3F
														t0 |= 0x80
														mem8[dst] = t0
														dst += 1
														s_out += 2
													else
														movi @t1, 0x10000
														if s_cp <u t1 then
															t0 = s_out
															t0 += 3
															if t0 >u s_lim then
																break
															end
															t0 = s_cp
															t0 >>= 12
															t0 |= 0xE0
															mem8[dst] = t0
															dst += 1
															t0 = s_cp
															t0 >>= 6
															t0 &= 0x3F
															t0 |= 0x80
															mem8[dst] = t0
															dst += 1
															t0 = s_cp
															t0 &= 0x3F
															t0 |= 0x80
															mem8[dst] = t0
															dst += 1
															s_out += 3
														else
															t0 = s_out
															t0 += 4
															if t0 >u s_lim then
																break
															end
															t0 = s_cp
															t0 >>= 18
															t0 |= 0xF0
															mem8[dst] = t0
															dst += 1
															t0 = s_cp
															t0 >>= 12
															t0 &= 0x3F
															t0 |= 0x80
															mem8[dst] = t0
															dst += 1
															t0 = s_cp
															t0 >>= 6
															t0 &= 0x3F
															t0 |= 0x80
															mem8[dst] = t0
															dst += 1
															t0 = s_cp
															t0 &= 0x3F
															t0 |= 0x80
															mem8[dst] = t0
															dst += 1
															s_out += 4
														end
													end
												end

												t0 = 0
												mem8[dst] = t0
												res = s_out
											end
											ret
										end

									// open(w: *Watcher, scratch: *u8, scratch_cap: usize) -> 0 or -errno
									align 4
									open:
										do
											let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
											let res @ abi.ret0, t0 @ abi.t0
											let s_w @ abi.s0, s_buf @ abi.s1, s_cap @ abi.s2

											if a0 == 0 then
												res = -_W_EINVAL
												ret
											end
											if a1 == 0 then
												res = -_W_EINVAL
												ret
											end
											movi @t0, MIN_SCRATCH_BYTES
											if a2 <u t0 then
												res = -_W_EINVAL
												ret
											end

											frame save abi.lr, abi.s0, abi.s1, abi.s2, outargs 32, align 16
												s_w = a0
												s_buf = a1
												s_cap = a2

												// CreateEventA(NULL, TRUE /*manual-reset*/, FALSE, NULL)
												a0 = 0
												a1 = 1
												a2 = 0
												a3 = 0
												addr.near @t0, iat_CreateEventA
												t0 = mem64[t0]
												invoke_ind @t0 // advise:contract iat_CreateEventA

												if res == 0 then
													t0 = -1
													mem64[s_w + Watcher.handle] = t0
													res = -1
												else
													mem64[s_w + Watcher.handle] = res
													mem64[s_w + Watcher.scratch] = s_buf
													mem64[s_w + Watcher.scratch_cap] = s_cap
													t0 = 0
													mem64[s_w + Watcher.buf_pos] = t0
													mem64[s_w + Watcher.buf_len] = t0
													t0 = -1
													mem64[s_w + Watcher.aux0] = t0
													t0 = 0
													mem64[s_w + Watcher.aux1] = t0
													mem64[s_w + Watcher.aux2] = t0
													res = 0
												end
											end
											ret
										end

									// add(w: *Watcher, path: *const u8, mask: u32) -> watch_id (0) or -errno
									align 4
									add:
										do
											let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
											let res @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
											let s_w @ abi.s0, s_path @ abi.s1, s_flt @ abi.s2, s_dir @ abi.s3

											if a0 == 0 then
												res = -_W_EINVAL
												ret
											end
											if a1 == 0 then
												res = -_W_EINVAL
												ret
											end
											t0 = mem64[a0 + Watcher.handle]
											t1 = -1
											if t0 == t1 then
												res = -_W_EBADF
												ret
											end
											if t0 == 0 then
												res = -_W_EBADF
												ret
											end
											t0 = mem64[a0 + Watcher.aux0]
											if t0 ~= t1 then
												res = -_W_EBUSY
												ret
											end

											// Translate canonical mask -> Win32 FILE_NOTIFY_CHANGE_* filter
											t1 = 0
											t0 = a2
											movi @a3, WATCH_CREATE | WATCH_REMOVE | WATCH_RENAME
											t0 &= a3
											if t0 ~= 0 then
												t1 |= w32.FILE_NOTIFY_CHANGE_FILE_NAME | w32.FILE_NOTIFY_CHANGE_DIR_NAME
											end
											t0 = a2
											t0 &= WATCH_MODIFY
											if t0 ~= 0 then
												movi @t0, w32.FILE_NOTIFY_CHANGE_LAST_WRITE | w32.FILE_NOTIFY_CHANGE_SIZE | w32.FILE_NOTIFY_CHANGE_ATTRIBUTES
												t1 |= t0
											end
											if t1 == 0 then
												res = -_W_EINVAL
												ret
											end

											frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, outargs 64, align 16
												s_w = a0
												s_path = a1
												s_flt = t1

												// CreateFileA(path, FILE_LIST_DIRECTORY, SHARE_R|W|D, NULL, OPEN_EXISTING, BACKUP|OVERLAPPED, NULL)
												a0 = s_path
												a1 = w32.FILE_LIST_DIRECTORY
												a2 = w32.FILE_SHARE_READ | w32.FILE_SHARE_WRITE | w32.FILE_SHARE_DELETE
												a3 = 0
												movi @t0, w32.FILE_FLAG_BACKUP_SEMANTICS | w32.FILE_FLAG_OVERLAPPED
												if_arch aarch64
													mov w4, w32.OPEN_EXISTING
													mov w5, @t0:32
													mov x6, 0
												elseif_arch x86_64
													mov dword [rsp + 32], w32.OPEN_EXISTING
													mov [rsp + 40], @t0:32
													mov qword [rsp + 48], 0
												end
												addr.near @t1, iat_CreateFileA
												t1 = mem64[t1]
												invoke_ind @t1 // advise:contract iat_CreateFileA

												t1 = -1
												if res == t1 then
													res = -_W_ENOENT
													goto .win_add_ret
												end
												s_dir = res

												mem64[s_w + Watcher.aux0] = s_dir
												mem64[s_w + Watcher.aux1] = s_flt
												t0 = 0
												mem64[s_w + Watcher.aux2] = t0
												mem64[s_w + Watcher.buf_pos] = t0
												mem64[s_w + Watcher.buf_len] = t0

												a0 = s_w
												invoke _win_arm
												if res <s 0 then
													a0 = s_dir
													addr.near @t1, iat_CloseHandle
													t1 = mem64[t1]
													invoke_ind @t1 // advise:contract iat_CloseHandle
													t0 = -1
													mem64[s_w + Watcher.aux0] = t0
													res = -1
												else
													res = 0
												end

												.win_add_ret:
											end
											ret
										end

									// remove(w: *Watcher, watch_id: i64) -> 0 or -errno
									align 4
									remove:
										do
											let a0 @ abi.arg0, a1 @ abi.arg1
											let res @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
											let s_w @ abi.s0, s_dir @ abi.s1

											if a0 == 0 then
												res = -_W_EINVAL
												ret
											end
											if a1 ~= 0 then
												res = -_W_EINVAL
												ret
											end
											t0 = mem64[a0 + Watcher.aux0]
											t1 = -1
											if t0 == t1 then
												res = -_W_ENOENT
												ret
											end

											frame save abi.lr, abi.s0, abi.s1, outargs 32, align 16
												s_w = a0
												s_dir = t0

												t0 = mem64[s_w + Watcher.aux2]
												if t0 ~= 0 then
													a0 = s_dir
													a1 = mem64[s_w + Watcher.scratch]
													addr.near @t1, iat_CancelIoEx
													t1 = mem64[t1]
													invoke_ind @t1 // advise:contract iat_CancelIoEx
													t0 = 0
													mem64[s_w + Watcher.aux2] = t0
												end

												a0 = s_dir
												addr.near @t1, iat_CloseHandle
												t1 = mem64[t1]
												invoke_ind @t1 // advise:contract iat_CloseHandle

												t0 = -1
												mem64[s_w + Watcher.aux0] = t0
												t0 = 0
												mem64[s_w + Watcher.aux1] = t0
												mem64[s_w + Watcher.buf_pos] = t0
												mem64[s_w + Watcher.buf_len] = t0
												res = 0
											end
											ret
										end

									// poll_fd(w: *const Watcher) -> event handle or -1
									align 4
									poll_fd:
										do
											let a0 @ abi.arg0, res @ abi.ret0

											if a0 == 0 then
												res = -1
												ret
											end
											res = mem64[a0 + Watcher.handle]
											ret
										end

									// next_event(w: *Watcher, out: *WatchEvent, timeout_ms: i32) -> 1 (event), 0 (timeout), <0 (error)
									align 4
									next_event:
										do
											let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
											let res @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
											let s_w @ abi.s0, s_out @ abi.s1, s_to @ abi.s2, s_rec @ abi.s3

											if a0 == 0 then
												res = -_W_EINVAL
												ret
											end
											if a1 == 0 then
												res = -_W_EINVAL
												ret
											end
											t0 = mem64[a0 + Watcher.handle]
											t1 = -1
											if t0 == t1 then
												res = -_W_EBADF
												ret
											end
											t0 = mem64[a0 + Watcher.aux0]
											if t0 == t1 then
												res = -_W_EBADF
												ret
											end
											a2 = sext32(a2)

											frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, outargs 32, locals(xfer: u32), align 16
												s_w = a0
												s_out = a1
												s_to = a2

												.win_try_buf:
												t0 = mem64[s_w + Watcher.buf_pos]
												t1 = mem64[s_w + Watcher.buf_len]
												a0 = t0
												a0 += w32.FileNotifyInformation.SIZE
												if a0 <=u t1 then
													s_rec = mem64[s_w + Watcher.scratch]
													s_rec += _W_NOTIFY_OFF
													s_rec += t0

													// Remaining bytes available after 12-byte FileNotifyInformation header
													s_to = t1
													s_to -= a0

													// Advance buf_pos via NextEntryOffset
													a0:32 = mem32[s_rec + w32.FileNotifyInformation.next_entry_offset]
													if a0 == 0 then
														t0 = 0
														mem64[s_w + Watcher.buf_pos] = t0
														mem64[s_w + Watcher.buf_len] = t0
													else
														t0 += a0
														if t0 >=u t1 then
															t0 = 0
															mem64[s_w + Watcher.buf_pos] = t0
															mem64[s_w + Watcher.buf_len] = t0
														else
															mem64[s_w + Watcher.buf_pos] = t0
														end
													end

													// Map Win32 FILE_ACTION_* -> canonical WATCH_*
													a0:32 = mem32[s_rec + w32.FileNotifyInformation.action]
													a1 = WATCH_MODIFY
													if a0 == w32.FILE_ACTION_ADDED then
														a1 = WATCH_CREATE
													elseif a0 == w32.FILE_ACTION_REMOVED then
														a1 = WATCH_REMOVE
													elseif a0 == w32.FILE_ACTION_RENAMED_OLD_NAME then
														a1 = WATCH_RENAME
													elseif a0 == w32.FILE_ACTION_RENAMED_NEW_NAME then
														a1 = WATCH_RENAME
													end

													t0 = 0
													mem64[s_out + WatchEvent.watch_id] = t0
													mem32[s_out + WatchEvent.mask] = a1:32
													mem32[s_out + WatchEvent.cookie] = t0:32
													mem32[s_out + WatchEvent._pad] = t0:32

													// Decode UTF-16LE filename (clamped to remaining buffer bytes) to UTF-8 in out.name
													a0 = s_rec
													a0 += w32.FileNotifyInformation.SIZE
													t0:32 = mem32[s_rec + w32.FileNotifyInformation.file_name_length]
													if t0 >u s_to then
														t0 = s_to
													end
													a1 = t0
													a2 = s_out
													a2 += WatchEvent.name
													a3 = MAX_NAME_BYTES
													invoke _utf16le_to_utf8 // advise:ignore alias-clobber
													mem32[s_out + WatchEvent.name_len] = res:32

													// Re-arm ReadDirectoryChangesW if buffer was drained
													t0 = mem64[s_w + Watcher.buf_len]
													if t0 == 0 then
														a0 = s_w
														invoke _win_arm
													end

													res = 1
													goto .win_next_ret
												end

												// Buffer empty or trailing fragment < FileNotifyInformation.SIZE: reset
												t0 = 0
												mem64[s_w + Watcher.buf_pos] = t0
												mem64[s_w + Watcher.buf_len] = t0

												// Buffer empty: ensure ReadDirectoryChangesW is armed
												t0 = mem64[s_w + Watcher.aux2]
												if t0 == 0 then
													a0 = s_w
													invoke _win_arm
													if res <s 0 then
														goto .win_next_ret
													end
												end

												// WaitForSingleObject(hEvent, dwMilliseconds)
												a0 = mem64[s_w + Watcher.handle]
												if s_to <s 0 then
													movi @a1, w32.INFINITE
												else
													a1:32 = s_to:32
												end
												addr.near @t1, iat_WaitForSingleObject
												t1 = mem64[t1]
												invoke_ind @t1 // advise:contract iat_WaitForSingleObject

												t0:32 = res:32
												movi @t1, w32.WAIT_TIMEOUT
												if t0 == t1 then
													res = 0
													goto .win_next_ret
												end
												if t0 ~= w32.WAIT_OBJECT_0 then
													res = -1
													goto .win_next_ret
												end

												// GetOverlappedResult(hDir, ov, &xfer, FALSE)
												t0 = 0
												mem32[stack + frame.xfer] = t0:32
												a0 = mem64[s_w + Watcher.aux0]
												a1 = mem64[s_w + Watcher.scratch]
												addr_stack @a2, frame.xfer
												a3 = 0
												addr.near @t1, iat_GetOverlappedResult
												t1 = mem64[t1]
												invoke_ind @t1 // advise:contract iat_GetOverlappedResult

												t0 = 0
												mem64[s_w + Watcher.aux2] = t0
												t0:32 = res:32
												if t0 == 0 then
													res = -1
													goto .win_next_ret
												end

												t1:32 = mem32[stack + frame.xfer]
												if t1 == 0 then
													// Overflow: re-arm and deliver WATCH_OVERFLOW
													a0 = s_w
													invoke _win_arm
													t0 = 0
													mem64[s_out + WatchEvent.watch_id] = t0
													t1 = WATCH_OVERFLOW
													mem32[s_out + WatchEvent.mask] = t1:32
													mem32[s_out + WatchEvent.name_len] = t0:32
													mem32[s_out + WatchEvent.cookie] = t0:32
													mem32[s_out + WatchEvent._pad] = t0:32
													mem8[s_out + WatchEvent.name] = t0
													res = 1
													goto .win_next_ret
												end

												t0 = 0
												mem64[s_w + Watcher.buf_pos] = t0
												mem64[s_w + Watcher.buf_len] = t1
												goto .win_try_buf

												.win_next_ret:
											end
											ret
										end

									// close(w: *Watcher) -> 0 or -errno (idempotent)
									align 4
									close:
										do
											let a0 @ abi.arg0, a1 @ abi.arg1
											let res @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
											let s_w @ abi.s0, s_dir @ abi.s1, s_ev @ abi.s2

											if a0 == 0 then
												res = -_W_EINVAL
												ret
											end
											t0 = mem64[a0 + Watcher.handle]
											t1 = -1
											if t0 == t1 then
												res = 0
												ret
											end

											frame save abi.lr, abi.s0, abi.s1, abi.s2, outargs 32, align 16
												s_w = a0
												s_ev = t0
												s_dir = mem64[s_w + Watcher.aux0]

												t0 = -1
												mem64[s_w + Watcher.handle] = t0
												mem64[s_w + Watcher.aux0] = t0

												if s_dir ~= t0 then
													t0 = mem64[s_w + Watcher.aux2]
													if t0 ~= 0 then
														a0 = s_dir
														a1 = mem64[s_w + Watcher.scratch]
														addr.near @t1, iat_CancelIoEx
														t1 = mem64[t1]
														invoke_ind @t1 // advise:contract iat_CancelIoEx
													end
													a0 = s_dir
													addr.near @t1, iat_CloseHandle
													t1 = mem64[t1]
													invoke_ind @t1 // advise:contract iat_CloseHandle
												end

												if s_ev ~= 0 then
													a0 = s_ev
													addr.near @t1, iat_CloseHandle
													t1 = mem64[t1]
													invoke_ind @t1 // advise:contract iat_CloseHandle
												end

												t0 = 0
												mem64[s_w + Watcher.buf_pos] = t0
												mem64[s_w + Watcher.buf_len] = t0
												mem64[s_w + Watcher.aux1] = t0
												mem64[s_w + Watcher.aux2] = t0
												res = 0
											end
											ret
										end

									end

									dll_import k32, "KERNEL32.dll"
										CreateFileA
										CreateEventA
										ReadDirectoryChangesW
										WaitForSingleObject
										GetOverlappedResult
										CancelIoEx
										CloseHandle
										GetLastError
									end

									region iat, align=8
										emit k32_iat
									end

									region idt, align=4
										emit k32_idt
									end

									region rdata, align=8
										emit k32_rdata
									end

								else
									assert 0
								end
