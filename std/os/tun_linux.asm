// std/os/tun_linux.asm — Layer 2: Linux L3 TUN backend (/dev/net/tun + TUNSETIFF)
// Targets: `sysv_x64`, `aapcs64`. Dependencies: std/abi/linux.asm only.
// Emits 0 bytes on import. Caller emits `tun.text` (self-contained).

module_version 1, 0, 0

if_abi linux
	import "../abi/linux.asm" as sys
	import "tun_types.asm" as t

	_IFF_TUN        = 0x0001
	_IFF_NO_PI      = 0x1000
	_TUNSETIFF      = 0x400454ca
	_IFNAME_SIZE    = 16
	_IFREQ_SIZE     = 40
	_IFREQ_NAME_MAX = 15

	struct _IfReq, layout=c
		ifr_name:  u8[16]
		ifr_flags: u16
		_pad:      u8[22]
	end
	assert _IfReq.SIZE == 40
	assert _IfReq.ifr_name == 0
	assert _IfReq.ifr_flags == 16

	// ---- Contracts ----

	// hydro: function open(tun: *t.Tun, cfg: *const t.TunConfig): i64
	contract open
		inputs    abi.arg0, abi.arg1
		outputs   abi.ret0
		clobbers  abi.volatile_gp, flags
		stack_max 160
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
		stack_max 64
		stack_net 0
	end

	// hydro: function write(tun: *t.Tun, src: *const u8, len: usize): isize
	contract write
		inputs    abi.arg0, abi.arg1, abi.arg2
		outputs   abi.ret0
		clobbers  abi.volatile_gp, flags
		stack_max 64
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
		stack_max 64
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

	contract _valid_name
		inputs    abi.arg0, abi.arg1
		outputs   abi.ret0
		clobbers  abi.t0, abi.t1, flags
		stack_max 0
		stack_net 0
	end

	// ---- Implementation ----

	region text, align=16

	align 16
	_map_err:
		do
			let e @ abi.arg0, rv @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
			t1 = e
			t0 = -sys.EACCES
			if t1 == t0 then
				movi @rv, t.ERR_ACCESS
				ret
			end
			t0 = -sys.EPERM
			if t1 == t0 then
				movi @rv, t.ERR_ACCESS
				ret
			end
			t0 = -sys.ENOENT
			if t1 == t0 then
				movi @rv, t.ERR_NO_DEVICE
				ret
			end
			t0 = -sys.ENODEV
			if t1 == t0 then
				movi @rv, t.ERR_NO_DEVICE
				ret
			end
			t0 = -sys.ENXIO
			if t1 == t0 then
				movi @rv, t.ERR_NO_DEVICE
				ret
			end
			t0 = -sys.EBUSY
			if t1 == t0 then
				movi @rv, t.ERR_STATE
				ret
			end
			t0 = -sys.EAGAIN
			if t1 == t0 then
				movi @rv, t.ERR_AGAIN
				ret
			end
			t0 = -sys.EINVAL
			if t1 == t0 then
				movi @rv, t.ERR_INVAL
				ret
			end
			t0 = -sys.ENOMEM
			if t1 == t0 then
				movi @rv, t.ERR_NOMEM
				ret
			end
			t0 = -sys.ERANGE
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

	// Returns 1 when p[0..len] is a valid Linux interface name (1..15 chars).
	align 16
	_valid_name:
		do
			let p @ abi.arg0, n @ abi.arg1, rv @ abi.ret0, i @ abi.t0, c @ abi.t1
			if p == 0 then
				movi @rv, 0
				ret
			end
			if n == 0 then
				movi @rv, 0
				ret
			end
			if n >u _IFREQ_NAME_MAX then
				movi @rv, 0
				ret
			end
			i = 0
			while i <u n do
				c = mem8[p + i]
				if c:32 <u 0x21 then
					movi @rv, 0
					ret
				end
				if c:32 >u 0x7E then
					movi @rv, 0
					ret
				end
				if c:32 == '/' then
					movi @rv, 0
					ret
				end
				if c:32 == ':' then
					movi @rv, 0
					ret
				end
				i += 1
			end
			movi @rv, 1
			ret
		end

	align 16
	open:
		do
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4
			let rv @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
			let tun @ abi.s0, cfg @ abi.s1, fd @ abi.s2, nlen @ abi.s3, np @ abi.s4
			frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(ifr: _IfReq), align 16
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
				if nlen ~= 0 then
					if nlen >u _IFREQ_NAME_MAX then
						movi @rv, t.ERR_INVAL
						goto .ret
					end
					np = mem64[cfg + t.TunConfig.name]
					if np == 0 then
						movi @rv, t.ERR_INVAL
						goto .ret
					end
					a0 = np
					a1 = nlen
					invoke _valid_name
					if rv == 0 then
						movi @rv, t.ERR_INVAL
						goto .ret
					end
				end

				t0 = 0
				t1 = 0
				addr_stack @a4, frame.ifr
				while t0 <u _IFREQ_SIZE do
					mem64[a4 + t0] = t1
					t0 += 8
				end
				if nlen ~= 0 then
					np = mem64[cfg + t.TunConfig.name]
					addr_stack @a4, frame.ifr
					t0 = 0
					while t0 <u nlen do
						t1 = mem8[np + t0]
						mem8[a4 + t0] = t1:32
						t0 += 1
					end
				end
				t0 = _IFF_TUN | _IFF_NO_PI
				mem16[stack + frame.ifr + _IfReq.ifr_flags] = t0:32

				a0 = sys.AT_FDCWD
				addr.near @a1, _s_dev_net_tun
				movi @a2, sys.O_RDWR | sys.O_CLOEXEC
				t0 = mem32[cfg + t.TunConfig.flags]
				t0 &= t.TUN_NONBLOCK
				if t0 ~= 0 then
					a2 |= sys.O_NONBLOCK
				end
				a3 = 0
				if_arch x86
					xor r10d, r10d
				elseif_arch aarch64
				end
				sys_trap sys.SYS_OPENAT
				if rv <s 0 then
					a0 := rv
					invoke _map_err
					goto .ret
				end
				fd = rv

				a0 = fd
				movi @a1, _TUNSETIFF
				addr_stack @a2, frame.ifr
				sys_trap sys.SYS_IOCTL
				if rv <s 0 then
					t0 = rv
					mem64[stack + frame.ifr + 0] = t0
					a0 = fd
					sys_trap sys.SYS_CLOSE
					a0 = mem64[stack + frame.ifr + 0]
					invoke _map_err
					goto .ret
				end

				mem64[tun + t.Tun.handle] = fd
				t0 = mem32[cfg + t.TunConfig.flags]
				mem32[tun + t.Tun.flags] = t0:32
				t0 = t.BACKEND_LINUX
				mem32[tun + t.Tun.backend] = t0:32

				addr_stack @a3, frame.ifr
				a4 = tun
				a4 += t.Tun.name
				t0 = 0
				while t0 <u _IFREQ_NAME_MAX do
					t1 = mem8[a3 + t0]
					if t1:32 == 0 then
						break
					end
					mem8[a4 + t0] = t1:32
					t0 += 1
				end

				movi @t0, t.STATE_OPEN
				mem32[tun + t.Tun.state] = t0:32
				movi @rv, t.OK
				.ret:
			end
			ret
		end

	align 16
	close:
		do
			let a0 @ abi.arg0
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
					sys_trap sys.SYS_CLOSE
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
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
			let rv @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
			let tun @ abi.s0, dst @ abi.s1, cap @ abi.s2, fd @ abi.s3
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
				if a2 == 0 then
					movi @rv, t.ERR_INVAL
					goto .ret
				end
				dst = a1
				cap = a2
				fd = mem64[tun + t.Tun.handle]
				repeat
					a0 = fd
					a1 = dst
					a2 = cap
					sys_trap sys.SYS_READ
					t0 = -sys.EINTR
				until rv ~= t0
				if rv <s 0 then
					a0 := rv
					invoke _map_err
				end
				.ret:
			end
			ret
		end

	align 16
	write:
		do
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
			let rv @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
			let tun @ abi.s0, src @ abi.s1, len @ abi.s2, fd @ abi.s3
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
				fd = mem64[tun + t.Tun.handle]
				repeat
					a0 = fd
					a1 = src
					a2 = len
					sys_trap sys.SYS_WRITE
					t0 = -sys.EINTR
				until rv ~= t0
				if rv <s 0 then
					a0 := rv
					invoke _map_err
				end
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
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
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
				movi @a1, sys.F_GETFL
				a2 = 0
				sys_trap sys.SYS_FCNTL
				if rv <s 0 then
					a0 := rv
					invoke _map_err
					goto .ret
				end
				t0 = rv
				if en ~= 0 then
					t0 |= sys.O_NONBLOCK
				else
					movi @t1, ~sys.O_NONBLOCK
					t0 &= t1
				end
				a0 = fd
				movi @a1, sys.F_SETFL
				a2 = t0
				sys_trap sys.SYS_FCNTL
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

	_s_dev_net_tun: byte "/dev/net/tun", 0
	end
end
