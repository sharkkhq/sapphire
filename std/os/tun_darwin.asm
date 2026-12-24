// std/os/tun_darwin.asm — Layer 2: Darwin L3 TUN backend (SYSPROTO_CONTROL utun)
// Targets: `darwin_a64`, `darwin_x64`. Dependencies: std/abi/darwin.asm only.
// Emits 0 bytes on import. Caller emits `tun.text` (self-contained).
// Packet I/O adapts the utun 4-byte network-order address-family header so
// callers read/write raw IPv4/IPv6 packets exactly like the Linux backend.

module_version 1, 0, 0

if_abi darwin
	import "../abi/darwin.asm" as dar
	import "tun_types.asm" as t

	_PF_SYSTEM          = 32
	_SYSPROTO_CONTROL   = 2
	_AF_SYSTEM          = 32
	_AF_SYS_CONTROL     = 2
	_AF_INET6           = 30
	_UTUN_OPT_IFNAME    = 2
	_CTLIOCGINFO        = 0xc0644e03
	_SYS_GETSOCKOPT     = 118
	_SYS_READV          = 120
	_SYS_WRITEV         = 121
	_UTUN_NAME_MAX      = 1000000

	// Darwin BSD errno values (not all present in std/abi/darwin.asm).
	_EPERM   = 1
	_ENOENT  = 2
	_ENXIO   = 6
	_EBUSY   = 16
	_ENOMEM  = 12
	_EACCES  = 13
	_ENODEV  = 19
	_EAGAIN  = 35

	struct _SockAddrCtl, layout=c
		sc_len:      u8
		sc_family:   u8
		ss_sysaddr:  u16
		sc_id:       u32
		sc_unit:     u32
		sc_reserved: u32[5]
	end
	assert _SockAddrCtl.SIZE == 32
	assert _SockAddrCtl.sc_len == 0
	assert _SockAddrCtl.sc_family == 1
	assert _SockAddrCtl.ss_sysaddr == 2
	assert _SockAddrCtl.sc_id == 4
	assert _SockAddrCtl.sc_unit == 8
	assert _SockAddrCtl.sc_reserved == 12

	struct _CtlInfo, layout=c
		ctl_id:   u32
		ctl_name: u8[96]
	end
	assert _CtlInfo.SIZE == 100
	assert _CtlInfo.ctl_id == 0
	assert _CtlInfo.ctl_name == 4

	struct _IOVec, layout=c
		base: u64
		len:  u64
	end
	assert _IOVec.SIZE == 16
	assert _IOVec.base == 0
	assert _IOVec.len == 8

	// ---- Contracts ----

	// hydro: function open(tun: *t.Tun, cfg: *const t.TunConfig): i64
	contract open
		inputs    abi.arg0, abi.arg1
		outputs   abi.ret0
		clobbers  abi.volatile_gp, flags
		stack_max 352
		stack_net 0
	end

	// hydro: function close(tun: *t.Tun): i64
	contract close
		inputs    abi.arg0
		outputs   abi.ret0
		clobbers  abi.volatile_gp, flags
		stack_max 64
		stack_net 0
	end

	// hydro: function read(tun: *t.Tun, dst: *u8, cap: usize): isize
	contract read
		inputs    abi.arg0, abi.arg1, abi.arg2
		outputs   abi.ret0
		clobbers  abi.volatile_gp, flags
		stack_max 96
		stack_net 0
	end

	// hydro: function write(tun: *t.Tun, src: *const u8, len: usize): isize
	contract write
		inputs    abi.arg0, abi.arg1, abi.arg2
		outputs   abi.ret0
		clobbers  abi.volatile_gp, flags
		stack_max 96
		stack_net 0
	end

	// hydro: function name(tun: *const t.Tun, dst: *u8, cap: usize): isize
	contract name
		inputs    abi.arg0, abi.arg1, abi.arg2
		outputs   abi.ret0
		clobbers  abi.volatile_gp, flags
		stack_max 64
		stack_net 0
	end

	// hydro: function set_nonblock(tun: *t.Tun, enable: u32): i64
	contract set_nonblock
		inputs    abi.arg0, abi.arg1
		outputs   abi.ret0
		clobbers  abi.volatile_gp, flags
		stack_max 128
		stack_net 0
	end

	// hydro: function packet_family(packet: *const u8, len: usize): u32
	contract packet_family
		inputs    abi.arg0, abi.arg1
		outputs   abi.ret0
		clobbers  abi.t0, flags
		stack_max 0
		stack_net 0
	end

	contract _syscall3
		inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
		outputs   abi.ret0
		clobbers  abi.volatile_gp, flags
		stack_max 0
		stack_net 0
	end

	contract _syscall5
		inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5
		outputs   abi.ret0
		clobbers  abi.volatile_gp, flags
		stack_max 0
		stack_net 0
	end

	contract _map_err
		inputs    abi.arg0
		outputs   abi.ret0
		clobbers  abi.t0, abi.t1, flags
		stack_max 0
		stack_net 0
	end

	contract _clear_tun
		inputs    abi.arg0
		outputs   none
		clobbers  abi.t0, abi.t1, flags
		stack_max 0
		stack_net 0
	end

	contract _set_fd_nonblock
		inputs    abi.arg0, abi.arg1
		outputs   abi.ret0
		clobbers  abi.volatile_gp, flags
		stack_max 64
		stack_net 0
	end

	// ---- Implementation ----

	region text, align=16

	// _syscall3(a0..a2, syscall_number_in_a3) -> ret0 (negative errno on error)
	// Darwin BSD class syscalls: AArch64 x16 + svc #0x80; x86_64 0x2000000 | num.
	align 16
	_syscall3:
		do
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
			if_arch aarch64
				mov x16, @a3
				svc 0x80
				b.cc .sc3_ok_a
				neg x0, x0
				.sc3_ok_a:
			elseif_arch x86_64
				mov r11, @a3
				mov eax, 0x2000000
				or eax, r11d
				syscall
				jnc .sc3_ok_x
				neg rax
				.sc3_ok_x:
			end
			ret
		end

	// _syscall5(a0..a4, syscall_number_in_a5) -> ret0 (negative errno on error)
	align 16
	_syscall5:
		do
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
			let a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
			if_arch aarch64
				mov x16, @a5
				svc 0x80
				b.cc .sc5_ok_a
				neg x0, x0
				.sc5_ok_a:
			elseif_arch x86_64
				mov r11, @a5
				mov r10, @a3
				mov eax, 0x2000000
				or eax, r11d
				syscall
				jnc .sc5_ok_x
				neg rax
				.sc5_ok_x:
			end
			ret
		end

	align 16
	_map_err:
		do
			let e @ abi.arg0, rv @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
			t1 = e
			t0 = -_EACCES
			if t1 == t0 then
				movi @rv, t.ERR_ACCESS
				ret
			end
			t0 = -_EPERM
			if t1 == t0 then
				movi @rv, t.ERR_ACCESS
				ret
			end
			t0 = -_ENOENT
			if t1 == t0 then
				movi @rv, t.ERR_NO_DEVICE
				ret
			end
			t0 = -_ENODEV
			if t1 == t0 then
				movi @rv, t.ERR_NO_DEVICE
				ret
			end
			t0 = -_ENXIO
			if t1 == t0 then
				movi @rv, t.ERR_NO_DEVICE
				ret
			end
			t0 = -_EBUSY
			if t1 == t0 then
				movi @rv, t.ERR_STATE
				ret
			end
			t0 = -_EAGAIN
			if t1 == t0 then
				movi @rv, t.ERR_AGAIN
				ret
			end
			t0 = -dar.EINVAL
			if t1 == t0 then
				movi @rv, t.ERR_INVAL
				ret
			end
			t0 = -_ENOMEM
			if t1 == t0 then
				movi @rv, t.ERR_NOMEM
				ret
			end
			t0 = -dar.ERANGE
			if t1 == t0 then
				movi @rv, t.ERR_RANGE
				ret
			end
			movi @rv, t.ERR_IO
			ret
		end

	align 16
	_clear_tun:
		do
			let p @ abi.arg0, t0 @ abi.t0, t1 @ abi.t1
			if p == 0 then
				ret
			end
			t0 = 0
			t1 = 0
			while t0 <u t.Tun.SIZE do
				mem64[p + t0] = t1
				t0 += 8
			end
			ret
		end

	// Returns 0 or negative errno from F_GETFL/F_SETFL.
	align 16
	_set_fd_nonblock:
		do
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
			let rv @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
			let fd @ abi.s0, en @ abi.s1
			frame save abi.lr, abi.s0, abi.s1, align 16
				fd = a0
				en:32 = a1:32
				a0 = fd
				a1 = dar.F_GETFL
				a2 = 0
				a3 = dar.SYS_FCNTL
				invoke _syscall3
				if rv <s 0 then
					goto .ret
				end
				t0 = rv
				if en ~= 0 then
					t0 |= dar.O_NONBLOCK
				else
					movi @t1, ~dar.O_NONBLOCK
					t0 &= t1
				end
				a0 = fd
				a1 = dar.F_SETFL
				a2 = t0
				a3 = dar.SYS_FCNTL
				invoke _syscall3
				.ret:
			end
			ret
		end

	align 16
	open:
		do
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
			let a4 @ abi.arg4, a5 @ abi.arg5
			let rv @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
			let tun @ abi.s0, cfg @ abi.s1, fd @ abi.s2, unit @ abi.s3, nlen @ abi.s4
			frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(info: _CtlInfo, sc: _SockAddrCtl, ifname: u8[64], addrlen: u32, status: i64), align 16
				if a0 == 0 then
					movi @rv, t.ERR_INVAL
					goto .ret
				end
				tun = a0
				t0 = mem32[tun + t.Tun.state]
				movi @t1, t.STATE_OPEN
				if t0 == t1 then
					movi @rv, t.ERR_STATE
					goto .ret
				end
				a0 = tun
				invoke _clear_tun
				fd = -1

				if a1 == 0 then
					movi @rv, t.ERR_INVAL
					goto .ret
				end
				cfg = a1
				t0 = mem32[cfg + t.TunConfig.flags]
				t1 = t0
				t1 &= t.TUN_NONBLOCK
				if t1 ~= t0 then
					movi @rv, t.ERR_INVAL
					goto .ret
				end

				nlen:32 = mem32[cfg + t.TunConfig.name_len]
				if nlen >u t.TUN_NAME_MAX then
					movi @rv, t.ERR_INVAL
					goto .ret
				end
				unit = 0
				if nlen ~= 0 then
					if nlen <u 4 then
						movi @rv, t.ERR_INVAL
						goto .ret
					end
					a2 = mem64[cfg + t.TunConfig.name]
					if a2 == 0 then
						movi @rv, t.ERR_INVAL
						goto .ret
					end
					t0 = mem8[a2 + 0]
					if t0:32 ~= 'u' then
						movi @rv, t.ERR_INVAL
						goto .ret
					end
					t0 = mem8[a2 + 1]
					if t0:32 ~= 't' then
						movi @rv, t.ERR_INVAL
						goto .ret
					end
					t0 = mem8[a2 + 2]
					if t0:32 ~= 'u' then
						movi @rv, t.ERR_INVAL
						goto .ret
					end
					t0 = mem8[a2 + 3]
					if t0:32 ~= 'n' then
						movi @rv, t.ERR_INVAL
						goto .ret
					end
					if nlen >u 4 then
						a3 = 4
						a4 = 0
						while a3 <u nlen do
							t0 = mem8[a2 + a3]
							if t0:32 <u '0' then
								movi @rv, t.ERR_INVAL
								goto .ret
							end
							if t0:32 >u '9' then
								movi @rv, t.ERR_INVAL
								goto .ret
							end
							t0 -= '0'
							t1 = a4
							t1 <<= 3
							a4 <<= 1
							a4 += t1
							a4 += t0
							movi @t0, _UTUN_NAME_MAX
							if a4 >u t0 then
								movi @rv, t.ERR_INVAL
								goto .ret
							end
							a3 += 1
						end
						a4 += 1
						unit = a4
					end
				end

				// Zero CtlInfo (100 bytes) and SockAddrCtl (32 bytes).
				addr_stack @a2, frame.info
				t0 = 0
				t1 = 0
				while t0 <u 96 do
					mem64[a2 + t0] = t1
					t0 += 8
				end
				mem32[a2 + 96] = t1:32
				a3 = a2
				a3 += _CtlInfo.ctl_name
				addr.near @a4, _s_utun_control
				t0 = 0
				while t0 <u 96 do
					t1 = mem8[a4 + t0]
					if t1:32 == 0 then
						break
					end
					mem8[a3 + t0] = t1:32
					t0 += 1
				end

				addr_stack @a2, frame.sc
				t0 = 0
				t1 = 0
				while t0 <u _SockAddrCtl.SIZE do
					mem64[a2 + t0] = t1
					t0 += 8
				end
				addr_stack @a2, frame.ifname
				t0 = 0
				t1 = 0
				while t0 <u 64 do
					mem64[a2 + t0] = t1
					t0 += 8
				end

				// socket(PF_SYSTEM, SOCK_DGRAM, SYSPROTO_CONTROL)
				a0 = _PF_SYSTEM
				a1 = dar.SOCK_DGRAM
				a2 = _SYSPROTO_CONTROL
				a3 = dar.SYS_SOCKET
				invoke _syscall3
				if rv <s 0 then
					a0 := rv
					invoke _map_err
					goto .ret
				end
				fd = rv

				// FD_CLOEXEC
				a0 = fd
				a1 = dar.F_SETFD
				a2 = dar.FD_CLOEXEC
				a3 = dar.SYS_FCNTL
				invoke _syscall3
				if rv <s 0 then
					a0 := rv
					invoke _map_err
					t0 = rv
					mem64[stack + frame.status] = t0
					goto .fail
				end

				// ioctl(fd, CTLIOCGINFO, &info)
				a0 = fd
				movi @a1, _CTLIOCGINFO
				addr_stack @a2, frame.info
				a3 = dar.SYS_IOCTL
				invoke _syscall3
				if rv <s 0 then
					a0 := rv
					invoke _map_err
					t0 = rv
					mem64[stack + frame.status] = t0
					goto .fail
				end

				// Fill sockaddr_ctl and connect().
				addr_stack @a2, frame.sc
				addr_stack @a3, frame.info
				t0:32 = mem32[a3 + _CtlInfo.ctl_id]
				mem32[a2 + _SockAddrCtl.sc_id] = t0:32
				t0 = _SockAddrCtl.SIZE
				mem8[a2 + _SockAddrCtl.sc_len] = t0:32
				t0 = _AF_SYSTEM
				mem8[a2 + _SockAddrCtl.sc_family] = t0:32
				t0 = _AF_SYS_CONTROL
				mem16[a2 + _SockAddrCtl.ss_sysaddr] = t0:32
				t0 = unit
				mem32[a2 + _SockAddrCtl.sc_unit] = t0:32
				a0 = fd
				a1 = a2
				a2 = _SockAddrCtl.SIZE
				a3 = dar.SYS_CONNECT
				invoke _syscall3
				if rv <s 0 then
					a0 := rv
					invoke _map_err
					t0 = rv
					mem64[stack + frame.status] = t0
					goto .fail
				end

				// getsockopt(fd, SYSPROTO_CONTROL, UTUN_OPT_IFNAME, ifname, &addrlen)
				t0 = 64
				mem32[stack + frame.addrlen] = t0:32
				a0 = fd
				a1 = _SYSPROTO_CONTROL
				a2 = _UTUN_OPT_IFNAME
				addr_stack @a3, frame.ifname
				addr_stack @a4, frame.addrlen
				a5 = _SYS_GETSOCKOPT
				invoke _syscall5
				if rv <s 0 then
					a0 := rv
					invoke _map_err
					t0 = rv
					mem64[stack + frame.status] = t0
					goto .fail
				end

				t0 = mem32[cfg + t.TunConfig.flags]
				t0 &= t.TUN_NONBLOCK
				if t0 ~= 0 then
					a0 = fd
					a1 = 1
					invoke _set_fd_nonblock
					if rv <s 0 then
						a0 := rv
						invoke _map_err
						t0 = rv
						mem64[stack + frame.status] = t0
						goto .fail
					end
				end

				// Copy kernel-assigned interface name.
				addr_stack @a2, frame.ifname
				a3 = tun
				a3 += t.Tun.name
				t0 = 0
				while t0 <u t.TUN_NAME_MAX do
					t1 = mem8[a2 + t0]
					if t1:32 == 0 then
						break
					end
					mem8[a3 + t0] = t1:32
					t0 += 1
				end

				mem64[tun + t.Tun.handle] = fd
				t0 = mem32[cfg + t.TunConfig.flags]
				mem32[tun + t.Tun.flags] = t0:32
				movi @t0, t.BACKEND_DARWIN
				mem32[tun + t.Tun.backend] = t0:32
				movi @t0, t.STATE_OPEN
				mem32[tun + t.Tun.state] = t0:32
				movi @rv, t.OK
				goto .ret
				.fail:
				if fd >=s 0 then
					a0 = fd
					a1 = 0
					a2 = 0
					a3 = dar.SYS_CLOSE
					invoke _syscall3
				end
				rv = mem64[stack + frame.status]
				.ret:
			end
			ret
		end

	align 16
	close:
		do
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
			let rv @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
			let tun @ abi.s0, fd @ abi.s1, status @ abi.s2
			frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
				if a0 == 0 then
					movi @rv, t.ERR_INVAL
					goto .ret
				end
				tun = a0
				t0 = mem32[tun + t.Tun.state]
				if t0 == t.STATE_CLOSED then
					movi @rv, t.OK
					goto .ret
				end
				movi @t1, t.STATE_OPEN
				if t0 ~= t1 then
					movi @rv, t.ERR_INVAL
					goto .ret
				end

				fd = mem64[tun + t.Tun.handle]
				movi @status, t.OK
				if fd >=s 0 then
					a0 = fd
					a1 = 0
					a2 = 0
					a3 = dar.SYS_CLOSE
					invoke _syscall3
					if rv <s 0 then
						a0 := rv
						invoke _map_err
						status = rv
					end
				end
				a0 = tun
				invoke _clear_tun
				rv = status
				.ret:
			end
			ret
		end

	align 16
	read:
		do
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
			let a4 @ abi.arg4, a5 @ abi.arg5
			let rv @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
			let tun @ abi.s0, dst @ abi.s1, cap @ abi.s2, fd @ abi.s3, total @ abi.s4
			frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(iov: _IOVec[2], hdr: u8[4]), align 16
				if a0 == 0 then
					movi @rv, t.ERR_INVAL
					goto .ret
				end
				tun = a0
				t0 = mem32[tun + t.Tun.state]
				movi @t1, t.STATE_OPEN
				if t0 ~= t1 then
					movi @rv, t.ERR_CLOSED
					goto .ret
				end
				if a1 == 0 then
					movi @rv, t.ERR_INVAL
					goto .ret
				end
				if a2 == 0 then
					movi @rv, t.ERR_INVAL
					goto .ret
				end
				dst = a1
				cap = a2
				fd = mem64[tun + t.Tun.handle]
				repeat
					addr_stack @a2, frame.iov
					addr_stack @a4, frame.hdr
					mem64[a2 + _IOVec.base] = a4
					t0 = 4
					mem64[a2 + _IOVec.len] = t0
					mem64[a2 + _IOVec.SIZE + _IOVec.base] = dst
					mem64[a2 + _IOVec.SIZE + _IOVec.len] = cap
					a0 = fd
					a1 = a2
					a2 = 2
					a3 = _SYS_READV
					invoke _syscall3
					t0 = -dar.EINTR
				until rv ~= t0
				if rv <s 0 then
					a0 := rv
					invoke _map_err
					goto .ret
				end
				total = rv
				if total <s 4 then
					movi @rv, t.ERR_INVAL
					goto .ret
				end
				addr_stack @a2, frame.hdr
				t0 = mem8[a2 + 0]
				if t0:32 ~= 0 then
					movi @rv, t.ERR_INVAL
					goto .ret
				end
				t0 = mem8[a2 + 1]
				if t0:32 ~= 0 then
					movi @rv, t.ERR_INVAL
					goto .ret
				end
				t0 = mem8[a2 + 2]
				if t0:32 ~= 0 then
					movi @rv, t.ERR_INVAL
					goto .ret
				end
				t1 = mem8[a2 + 3]
				if t1:32 ~= 2 then
					if t1:32 ~= _AF_INET6 then
						movi @rv, t.ERR_INVAL
						goto .ret
					end
				end
				a0 = dst
				a1 = total
				a1 -= 4
				invoke packet_family
				if t1:32 == 2 then
					if rv ~= t.TUN_IPV4 then
						movi @rv, t.ERR_INVAL
						goto .ret
					end
				else
					if rv ~= t.TUN_IPV6 then
						movi @rv, t.ERR_INVAL
						goto .ret
					end
				end
				rv = total
				rv -= 4
				.ret:
			end
			ret
		end

	align 16
	write:
		do
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
			let a4 @ abi.arg4, a5 @ abi.arg5
			let rv @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
			let tun @ abi.s0, src @ abi.s1, len @ abi.s2, fd @ abi.s3, family @ abi.s4
			frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(iov: _IOVec[2], hdr: u8[4]), align 16
				if a0 == 0 then
					movi @rv, t.ERR_INVAL
					goto .ret
				end
				tun = a0
				t0 = mem32[tun + t.Tun.state]
				movi @t1, t.STATE_OPEN
				if t0 ~= t1 then
					movi @rv, t.ERR_CLOSED
					goto .ret
				end
				if a1 == 0 then
					movi @rv, t.ERR_INVAL
					goto .ret
				end
				if a2 == 0 then
					movi @rv, t.ERR_INVAL
					goto .ret
				end
				movi @t0, t.TUN_MAX_PACKET
				if a2 >u t0 then
					movi @rv, t.ERR_INVAL
					goto .ret
				end
				src = a1
				len = a2
				a0 = src
				a1 = len
				invoke packet_family
				if rv == t.TUN_IPV4 then
					family:32 = 2
				else
					if rv ~= t.TUN_IPV6 then
						movi @rv, t.ERR_INVAL
						goto .ret
					end
					family:32 = _AF_INET6
				end
				fd = mem64[tun + t.Tun.handle]
				repeat
					addr_stack @a2, frame.hdr
					t0 = 0
					mem8[a2 + 0] = t0:32
					mem8[a2 + 1] = t0:32
					mem8[a2 + 2] = t0:32
					t0:32 = family:32
					mem8[a2 + 3] = t0:32

					addr_stack @a2, frame.iov
					addr_stack @a4, frame.hdr
					mem64[a2 + _IOVec.base] = a4
					t0 = 4
					mem64[a2 + _IOVec.len] = t0
					mem64[a2 + _IOVec.SIZE + _IOVec.base] = src
					mem64[a2 + _IOVec.SIZE + _IOVec.len] = len
					a0 = fd
					a1 = a2
					a2 = 2
					a3 = _SYS_WRITEV
					invoke _syscall3
					t0 = -dar.EINTR
				until rv ~= t0
				if rv <s 0 then
					a0 := rv
					invoke _map_err
					goto .ret
				end
				t0 = len
				t0 += 4
				if rv ~= t0 then
					movi @rv, t.ERR_IO
					goto .ret
				end
				rv = len
				.ret:
			end
			ret
		end

	align 16
	name:
		do
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a4 @ abi.arg4
			let rv @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
			let tun @ abi.s0, dst @ abi.s1, cap @ abi.s2, namelen @ abi.s3
			frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, align 16
				if a0 == 0 then
					movi @rv, t.ERR_INVAL
					goto .ret
				end
				tun = a0
				t0 = mem32[tun + t.Tun.state]
				movi @t1, t.STATE_OPEN
				if t0 ~= t1 then
					movi @rv, t.ERR_CLOSED
					goto .ret
				end
				if a1 == 0 then
					movi @rv, t.ERR_INVAL
					goto .ret
				end
				dst = a1
				cap = a2
				namelen = 0
				a4 = tun
				a4 += t.Tun.name
				while namelen <u t.TUN_NAME_MAX do
					t0 = mem8[a4 + namelen]
					if t0:32 == 0 then
						break
					end
					namelen += 1
				end
				t0 = namelen
				t0 += 1
				if cap <u t0 then
					movi @rv, t.ERR_RANGE
					goto .ret
				end
				t0 = 0
				while t0 <u namelen do
					t1 = mem8[a4 + t0]
					mem8[dst + t0] = t1:32
					t0 += 1
				end
				t1 = 0
				mem8[dst + namelen] = t1:32
				rv = namelen
				.ret:
			end
			ret
		end

	align 16
	set_nonblock:
		do
			let a0 @ abi.arg0, a1 @ abi.arg1
			let rv @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
			let tun @ abi.s0, fd @ abi.s1, en @ abi.s2
			frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
				if a0 == 0 then
					movi @rv, t.ERR_INVAL
					goto .ret
				end
				tun = a0
				t0 = mem32[tun + t.Tun.state]
				movi @t1, t.STATE_OPEN
				if t0 ~= t1 then
					movi @rv, t.ERR_CLOSED
					goto .ret
				end
				en:32 = a1:32
				fd = mem64[tun + t.Tun.handle]
				a0 = fd
				a1 = en
				invoke _set_fd_nonblock
				if rv <s 0 then
					a0 := rv
					invoke _map_err
					goto .ret
				end
				t0 = mem32[tun + t.Tun.flags]
				if en ~= 0 then
					t0 |= t.TUN_NONBLOCK
				else
					movi @t1, ~t.TUN_NONBLOCK
					t0 &= t1
				end
				mem32[tun + t.Tun.flags] = t0:32
				movi @rv, t.OK
				.ret:
			end
			ret
		end

	align 16
	packet_family:
		do
			let p @ abi.arg0, n @ abi.arg1, rv @ abi.ret0, t0 @ abi.t0
			if p == 0 then
				movi @rv, 0
				ret
			end
			if n == 0 then
				movi @rv, 0
				ret
			end
			t0 = mem8[p]
			t0 >>= 4
			if t0:32 == 4 then
				if n <u 20 then
					movi @rv, 0
					ret
				end
				movi @rv, t.TUN_IPV4
				ret
			end
			if t0:32 == 6 then
				if n <u 40 then
					movi @rv, 0
					ret
				end
				movi @rv, t.TUN_IPV6
				ret
			end
			movi @rv, 0
			ret
		end

	_s_utun_control: byte "com.apple.net.utun_control", 0
	end
end
