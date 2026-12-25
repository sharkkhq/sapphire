// std/os/net_darwin.asm — Layer 2: Dual-Arch macOS BSD TCP/UDP Networking & DNS Resolver (raw XNU syscalls)
// Targets: `darwin_a64` (Apple Silicon ARM64) & `darwin_x64` (macOS x86-64).
// Dependencies: Layer 0 (std/abi/darwin.asm) only (100% self-contained `emit net.text`).
// Zero libc, zero hidden globals, 0 bytes emitted on import, 100% contract-verified & pin-safe.
// Regions: text (plus 0-byte legacy `dns_text` compatibility stub)
//
// Matches std/os/net_linux.asm surface:
//   tcp_listen(ipv4_net_u32, port_host_u16, backlog)           -> listen_fd or -errno
//   tcp_accept(listen_fd, nonblock_flag)                       -> client_fd or -errno (SO_NOSIGPIPE + TCP_NODELAY)
//   tcp_accept_peer(listen_fd, nonblock_flag, out_peer)        -> client_fd or -errno (SO_NOSIGPIPE + TCP_NODELAY)
//   tcp_connect(ipv4_net_u32, port_host_u16)                   -> sock_fd or -errno (SO_NOSIGPIPE + TCP_NODELAY)
//   tcp_connect_nonblock(ipv4_net_u32, port_host_u16)          -> sock_fd (>=0, immediate or EINPROGRESS) or -errno
//   socket_error(fd)                                           -> 0 on success or -errno
//   local_port(fd)                                             -> host-order u16 port or -errno
//   set_nonblock(fd, enable)                                   -> 0 or -errno
//   set_sockopt(fd, level, optname, val_i32)                   -> 0 or -errno
//   get_sockopt(fd, level, optname, out_i32)                   -> 0 or -errno
//   send_all(fd, buf, len)                                     -> bytes sent or -errno
//   recv_some(fd, buf, len)                                    -> bytes read, 0=EOF, or -errno
//   udp_socket, udp_bind, udp_sendto, udp_recvfrom,
//   udp_socket6, udp_socket6_dual, udp_bind6, udp_connect6,
//   udp_sendto6, udp_recvfrom6, shutdown, close
//   resolve_ipv4(host_cstr)                                    -> net-order IPv4 u32 or -1

module_version 1, 0, 0

import "../abi/darwin.asm" as dar

if_abi darwin

	_SYS_GETSOCKOPT = 118
	_IPPROTO_TCP    = 6
	_IPPROTO_IPV6   = 41
	_IPV6_V6ONLY    = 27
	_TCP_NODELAY    = 1
	_SO_KEEPALIVE   = 0x0008
	_SO_SNDBUF      = 0x1001
	_SO_RCVBUF      = 0x1002
	_SO_ERROR       = 0x1007
	_SO_NOSIGPIPE   = 0x1022
	_EINPROGRESS    = 36
	_AF_INET6        = 30
	_SO_REUSEPORT    = 0x0200
	_LISTEN_SHARE    = 1
	_EADDRINUSE      = 48
	_ERR_ADDR_IN_USE = 98

	struct SockAddrIn6, layout=c
		sin6_len:      u8
		sin6_family:   u8
		sin6_port:     u16
		sin6_flowinfo: u32
		sin6_addr:     u8[16]
		sin6_scope_id: u32
	end
	assert SockAddrIn6.SIZE == 28
	assert SockAddrIn6.sin6_port == 2
	assert SockAddrIn6.sin6_addr == 8

	// ============================================================================
	// Unified Contracts (`darwin_a64`, `darwin_x64`)
	// ============================================================================

	// hydro: function set_nonblock(fd: i64, enable: u32): i64
	contract set_nonblock
		inputs    abi.arg0, abi.arg1
		outputs   abi.ret0
		clobbers  abi.volatile_gp, flags
		stack_max 32
		stack_net 0
	end

	// hydro: function local_port(fd: i64): i64
	contract local_port
		inputs    abi.arg0
		outputs   abi.ret0
		clobbers  abi.volatile_gp, flags
		stack_max 48
		stack_net 0
	end

	// hydro: function set_sockopt(fd: i64, level: u32, optname: u32, val_i32: i32): i64
	contract set_sockopt
		inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
		outputs   abi.ret0
		clobbers  abi.volatile_gp, flags
		stack_max 32
		stack_net 0
	end

	// hydro: function get_sockopt(fd: i64, level: u32, optname: u32, out_i32: *i32): i64
	contract get_sockopt
		inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
		outputs   abi.ret0
		clobbers  abi.volatile_gp, flags
		stack_max 32
		stack_net 0
	end

	// hydro: function socket_error(fd: i64): i64
	contract socket_error
		inputs    abi.arg0
		outputs   abi.ret0
		clobbers  abi.volatile_gp, flags
		stack_max 64
		stack_net 0
	end

	// hydro: function tcp_listen(ipv4_net: u32, port_host: u16, backlog: i32): i64
	contract tcp_listen
		inputs    abi.arg0, abi.arg1, abi.arg2
		outputs   abi.ret0
		clobbers  abi.volatile_gp, flags
		stack_max 144
		stack_net 0
	end

	// hydro: function tcp_listen_shared(ipv4_net: u32, port_host: u16, backlog: i32): i64
	contract tcp_listen_shared
		inputs    abi.arg0, abi.arg1, abi.arg2
		outputs   abi.ret0
		clobbers  abi.volatile_gp, flags
		stack_max 144
		stack_net 0
	end

	// hydro: function tcp_listen_ex(ipv4_net: u32, port_host: u16, backlog: i32, mode: u32): i64
	contract tcp_listen_ex
		inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
		outputs   abi.ret0
		clobbers  abi.volatile_gp, flags
		stack_max 144
		stack_net 0
	end

	// hydro: function tcp_listen6(addr: *const u8, port_host: u16, backlog: i32): i64
	contract tcp_listen6
		inputs    abi.arg0, abi.arg1, abi.arg2
		outputs   abi.ret0
		clobbers  abi.volatile_gp, flags
		stack_max 160
		stack_net 0
	end

	// hydro: function tcp_listen6_shared(addr: *const u8, port_host: u16, backlog: i32): i64
	contract tcp_listen6_shared
		inputs    abi.arg0, abi.arg1, abi.arg2
		outputs   abi.ret0
		clobbers  abi.volatile_gp, flags
		stack_max 160
		stack_net 0
	end

	// hydro: function tcp_listen6_ex(addr: *const u8, port_host: u16, backlog: i32, mode: u32): i64
	contract tcp_listen6_ex
		inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
		outputs   abi.ret0
		clobbers  abi.volatile_gp, flags
		stack_max 160
		stack_net 0
	end

	contract _tcp_listen_bind
		inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4
		outputs   abi.ret0
		clobbers  abi.volatile_gp, flags
		stack_max 80
		stack_net 0
	end

	// hydro: function tcp_accept(listen_fd: i64, nonblock: u32): i64
	contract tcp_accept
		inputs    abi.arg0, abi.arg1
		outputs   abi.ret0
		clobbers  abi.volatile_gp, flags
		stack_max 112
		stack_net 0
	end

	// hydro: function tcp_accept_peer(listen_fd: i64, nonblock: u32, out_peer: *u8): i64
	contract tcp_accept_peer
		inputs    abi.arg0, abi.arg1, abi.arg2
		outputs   abi.ret0
		clobbers  abi.volatile_gp, flags
		stack_max 112
		stack_net 0
	end

	// hydro: function tcp_connect(ipv4_net: u32, port_host: u16): i64
	contract tcp_connect
		inputs    abi.arg0, abi.arg1
		outputs   abi.ret0
		clobbers  abi.volatile_gp, flags
		stack_max 112
		stack_net 0
	end

	// hydro: function tcp_connect_nonblock(ipv4_net: u32, port_host: u16): i64
	contract tcp_connect_nonblock
		inputs    abi.arg0, abi.arg1
		outputs   abi.ret0
		clobbers  abi.volatile_gp, flags
		stack_max 112
		stack_net 0
	end

	// hydro: function send_all(fd: i64, buf: *const u8, len: usize): isize
	contract send_all
		inputs    abi.arg0, abi.arg1, abi.arg2
		outputs   abi.ret0
		clobbers  abi.volatile_gp, flags
		stack_max 64
		stack_net 0
	end

	// hydro: function send_some(fd: i64, buf: *const u8, len: usize): isize
	contract send_some
		inputs    abi.arg0, abi.arg1, abi.arg2
		outputs   abi.ret0
		clobbers  abi.volatile_gp, flags
		stack_max 48
		stack_net 0
	end

	// hydro: function recv_some(fd: i64, buf: *u8, len: usize): isize
	contract recv_some
		inputs    abi.arg0, abi.arg1, abi.arg2
		outputs   abi.ret0
		clobbers  abi.volatile_gp, flags
		stack_max 48
		stack_net 0
	end

	// hydro: function udp_socket(): i32
	contract udp_socket
		inputs    none
		outputs   abi.ret0
		clobbers  abi.volatile_gp, flags
		stack_max 16
		stack_net 0
	end

	// hydro: function udp_bind(sock: i32, ipv4_net: u32, port_host: u16): i32
	contract udp_bind
		inputs    abi.arg0, abi.arg1, abi.arg2
		outputs   abi.ret0
		clobbers  abi.volatile_gp, flags
		stack_max 48
		stack_net 0
	end

	// hydro: function udp_connect(sock: i32, ipv4_net: u32, port_host: u16): i32
	contract udp_connect
		inputs    abi.arg0, abi.arg1, abi.arg2
		outputs   abi.ret0
		clobbers  abi.volatile_gp, flags
		stack_max 48
		stack_net 0
	end

	// hydro: function udp_sendto(sock: i32, buf: *const u8, len: usize, dst_addr: *const u8): isize
	contract udp_sendto
		inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
		outputs   abi.ret0
		clobbers  abi.volatile_gp, flags
		stack_max 64
		stack_net 0
	end

	contract _udp_sendto
		inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4
		outputs   abi.ret0
		clobbers  abi.volatile_gp, flags
		stack_max 64
		stack_net 0
	end

	// hydro: function udp_recvfrom(sock: i32, buf: *u8, len: usize, src_addr: *u8): isize
	contract udp_recvfrom
		inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
		outputs   abi.ret0
		clobbers  abi.volatile_gp, flags
		stack_max 64
		stack_net 0
	end

	contract _udp_recvfrom
		inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4
		outputs   abi.ret0
		clobbers  abi.volatile_gp, flags
		stack_max 64
		stack_net 0
	end

	// hydro: function udp_socket6(): i32
	contract udp_socket6
		inputs    none
		outputs   abi.ret0
		clobbers  abi.volatile_gp, flags
		stack_max 128
		stack_net 0
	end

	// hydro: function udp_socket6_dual(): i32
	contract udp_socket6_dual
		inputs    none
		outputs   abi.ret0
		clobbers  abi.volatile_gp, flags
		stack_max 128
		stack_net 0
	end

	// hydro: function udp_bind6(sock: i32, addr: *const u8, port_host: u16): i32
	contract udp_bind6
		inputs    abi.arg0, abi.arg1, abi.arg2
		outputs   abi.ret0
		clobbers  abi.volatile_gp, flags
		stack_max 96
		stack_net 0
	end

	// hydro: function udp_connect6(sock: i32, addr: *const u8, port_host: u16): i32
	contract udp_connect6
		inputs    abi.arg0, abi.arg1, abi.arg2
		outputs   abi.ret0
		clobbers  abi.volatile_gp, flags
		stack_max 96
		stack_net 0
	end

	// hydro: function udp_sendto6(sock: i32, buf: *const u8, len: usize, dst_addr: *const u8): isize
	contract udp_sendto6
		inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
		outputs   abi.ret0
		clobbers  abi.volatile_gp, flags
		stack_max 96
		stack_net 0
	end

	// hydro: function udp_recvfrom6(sock: i32, buf: *u8, len: usize, src_addr: *u8): isize
	contract udp_recvfrom6
		inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
		outputs   abi.ret0
		clobbers  abi.volatile_gp, flags
		stack_max 96
		stack_net 0
	end

	// hydro: function shutdown(sock: i32, how: i32): i32
	contract shutdown
		inputs    abi.arg0, abi.arg1
		outputs   abi.ret0
		clobbers  abi.volatile_gp, flags
		stack_max 16
		stack_net 0
	end

	// hydro: function close(sock: i32): i32
	contract close
		inputs    abi.arg0
		outputs   abi.ret0
		clobbers  abi.volatile_gp, flags
		stack_max 16
		stack_net 0
	end

	contract _net_parse_ipv4
		inputs    abi.arg0, abi.arg1
		outputs   abi.ret0
		clobbers  abi.volatile_gp, flags
		stack_max 0
		stack_net 0
	end

	contract _net_dns_query_a
		inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
		outputs   abi.ret0
		clobbers  abi.volatile_gp, flags
		stack_max 0
		stack_net 0
	end

	contract _net_dns_resp_a
		inputs    abi.arg0, abi.arg1, abi.arg2
		outputs   abi.ret0
		clobbers  abi.volatile_gp, flags
		stack_max 0
		stack_net 0
	end

	contract _lookup_hosts
		inputs    abi.arg0, abi.arg1
		outputs   abi.ret0
		clobbers  abi.volatile_gp, flags
		stack_max 3200
		stack_net 0
	end

	contract _read_resolv_ns
		inputs    none
		outputs   abi.ret0
		clobbers  abi.volatile_gp, flags
		stack_max 1152
		stack_net 0
	end

	// hydro: function resolve_ipv4(host_cstr: *const u8): i64
	contract resolve_ipv4
		inputs    abi.arg0
		outputs   abi.ret0
		clobbers  abi.volatile_gp, flags
		stack_max 4608
		stack_net 0
	end

	// hydro: function resolve_ipv4_timeout(host_cstr: *const u8, timeout_ms: u32): i64
	contract resolve_ipv4_timeout
		inputs    abi.arg0, abi.arg1
		outputs   abi.ret0
		clobbers  abi.volatile_gp, flags
		stack_max 4352
		stack_net 0
	end

	// ============================================================================
	// Core Networking Region
	// ============================================================================

	region text, align=16

	// set_nonblock(arg0=fd, arg1=enable_u32) -> ret0=0 or -errno
	align 16
	set_nonblock:
		do
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
			let rv @ abi.ret0, t0 @ abi.t0
			let fd @ abi.s0, en @ abi.s1
			frame save abi.s0, abi.s1, align 16
				fd = a0
				en:32 = a1:32

				a0 = fd
				a1 = dar.F_GETFL
				a2 = 0
				if_arch aarch64
					mov x16, dar.SYS_FCNTL
					svc 0x80
					b.cc .snb_g_ok
					neg x0, x0
					.snb_g_ok:
				elseif_arch x86_64
					mov eax, 0x2000000 | dar.SYS_FCNTL
					syscall
					jnc .snb_g_ok
					neg rax
					.snb_g_ok:
				end
				if rv <s 0 then
					goto .ret
				end

				t0 = rv
				if en:32 ~= 0 then
					t0 |= dar.O_NONBLOCK
				else
					movi @a2, ~dar.O_NONBLOCK
					t0 &= a2
				end

				a0 = fd
				a1 = dar.F_SETFL
				a2 = t0
				if_arch aarch64
					mov x16, dar.SYS_FCNTL
					svc 0x80
					b.cc .snb_s_ok
					neg x0, x0
					.snb_s_ok:
				elseif_arch x86_64
					mov eax, 0x2000000 | dar.SYS_FCNTL
					syscall
					jnc .snb_s_ok
					neg rax
					.snb_s_ok:
				end
				if rv >=s 0 then
					rv = 0
				end
				.ret:
			end
			ret
		end

	// local_port(arg0=fd) -> ret0=host_u16_port or -errno
	align 16
	local_port:
		do
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
			let rv @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
			frame locals(sa: SockAddrIn6, slen: u32), align 16
				t0 = SockAddrIn6.SIZE
				mem32[stack + frame.slen] = t0:32
				addr_stack @a1, frame.sa
				addr_stack @a2, frame.slen
				if_arch aarch64
					mov x16, dar.SYS_GETSOCKNAME
					svc 0x80
					b.cc .lp_ok
					neg x0, x0
					.lp_ok:
				elseif_arch x86_64
					mov eax, 0x2000000 | dar.SYS_GETSOCKNAME
					syscall
					jnc .lp_ok
					neg rax
					.lp_ok:
				end
				if rv <s 0 then
					goto .ret
				end
				t0:32 = mem16[stack + frame.sa + dar.SockAddrIn.sin_port]
				t1 = t0
				t0 &= 0xFF
				t0 <<= 8
				t1 >>= 8
				t1 &= 0xFF
				rv = t0
				rv |= t1
				.ret:
			end
			ret
		end

	// set_sockopt(arg0=fd, arg1=level, arg2=optname, arg3=val_i32) -> ret0=0 or -errno
	align 16
	set_sockopt:
		do
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4
			frame locals(val: i32), align 16
				mem32[stack + frame.val] = a3:32
				addr_stack @a3, frame.val
				a4 = 4
				if_arch aarch64
					mov x16, dar.SYS_SETSOCKOPT
					svc 0x80
					b.cc .sso_ok
					neg x0, x0
					.sso_ok:
				elseif_arch x86_64
					mov r10, @a3
					mov eax, 0x2000000 | dar.SYS_SETSOCKOPT
					syscall
					jnc .sso_ok
					neg rax
					.sso_ok:
				end
			end
			ret
		end

	// get_sockopt(arg0=fd, arg1=level, arg2=optname, arg3=out_i32_ptr) -> ret0=0 or -errno
	align 16
	get_sockopt:
		do
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4
			let rv @ abi.ret0, t0 @ abi.t0
			if a3 == 0 then
				rv = -dar.EINVAL
				ret
			end
			frame locals(optlen: u32), align 16
				t0 = 4
				mem32[stack + frame.optlen] = t0:32
				addr_stack @a4, frame.optlen
				if_arch aarch64
					mov x16, _SYS_GETSOCKOPT
					svc 0x80
					b.cc .gso_ok
					neg x0, x0
					.gso_ok:
				elseif_arch x86_64
					mov r10, @a3
					mov eax, 0x2000000 | _SYS_GETSOCKOPT
					syscall
					jnc .gso_ok
					neg rax
					.gso_ok:
				end
			end
			ret
		end

	// socket_error(arg0=fd) -> ret0=0 on success or -errno
	align 16
	socket_error:
		do
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
			let rv @ abi.ret0, t0 @ abi.t0
			frame save abi.lr, locals(err: i32), align 16
				t0 = 0
				mem32[stack + frame.err] = t0:32
				movi @a1, dar.SOL_SOCKET
				movi @a2, _SO_ERROR
				addr_stack @a3, frame.err
				invoke get_sockopt
				if rv <s 0 then
					goto .ret
				end
				t0:32 = mem32[stack + frame.err]
				rv = sext32(t0)
				if rv >s 0 then
					rv = -rv
				end
				.ret:
			end
			ret
		end

	// _tcp_listen_bind(fd=arg0, sa=arg1, sa_len=arg2, backlog=arg3, mode=arg4)
	// Sets fast-restart SO_REUSEADDR; shared mode (bit 0) adds SO_REUSEPORT.
	// Closes fd on failure and normalizes EADDRINUSE to -ERR_ADDR_IN_USE.
	align 16
	_tcp_listen_bind:
		do
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4
			let rv @ abi.ret0, t0 @ abi.t0
			let fd @ abi.s0, sa @ abi.s1, salen @ abi.s2, backlog @ abi.s3, mode @ abi.s4
			frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
				fd = a0
				sa = a1
				salen:32 = a2:32
				backlog:32 = a3:32
				mode:32 = a4:32

				a0 = fd
				movi @a1, dar.SOL_SOCKET
				a2 = dar.SO_REUSEADDR
				a3 = 1
				invoke set_sockopt
				if rv <s 0 then
					goto .fail
				end

				t0 = mode
				t0 &= 1
				if t0 ~= 0 then
					a0 = fd
					movi @a1, dar.SOL_SOCKET
					a2 = _SO_REUSEPORT
					a3 = 1
					invoke set_sockopt
					if rv <s 0 then
						goto .fail
					end
				end

				a0 = fd
				a1 = sa
				a2 = salen
				if_arch aarch64
					mov x16, dar.SYS_BIND
					svc 0x80
					b.cc .tlb_bd_ok
					neg x0, x0
					.tlb_bd_ok:
				elseif_arch x86_64
					mov eax, 0x2000000 | dar.SYS_BIND
					syscall
					jnc .tlb_bd_ok
					neg rax
					.tlb_bd_ok:
				end
				if rv <s 0 then
					goto .listen_error
				end

				a0 = fd
				a1:32 = backlog:32
				if_arch aarch64
					mov x16, dar.SYS_LISTEN
					svc 0x80
					b.cc .tlb_ls_ok
					neg x0, x0
					.tlb_ls_ok:
				elseif_arch x86_64
					mov eax, 0x2000000 | dar.SYS_LISTEN
					syscall
					jnc .tlb_ls_ok
					neg rax
					.tlb_ls_ok:
				end
				if rv <s 0 then
					.listen_error:
					t0 = -_EADDRINUSE
					if rv == t0 then
						rv = -_ERR_ADDR_IN_USE
					end
					goto .fail
				end

				rv = fd
				goto .ret
				.fail:
				sa = rv
				a0 = fd
				invoke close
				rv = sa
				.ret:
			end
			ret
		end

	// tcp_listen(arg0=ipv4_net_u32, arg1=port_host_u16, arg2=backlog)
	// Default exclusive TCP listener (fast restart, no active port sharing).
	align 16
	tcp_listen:
		do
			let a3 @ abi.arg3
			a3 = 0
			tail_invoke tcp_listen_ex
		end
		ret

	// tcp_listen_shared(arg0=ipv4_net_u32, arg1=port_host_u16, arg2=backlog)
	// Explicit opt-in shared listener (SO_REUSEPORT).
	align 16
	tcp_listen_shared:
		do
			let a3 @ abi.arg3
			a3 = _LISTEN_SHARE
			tail_invoke tcp_listen_ex
		end
		ret

	// tcp_listen_ex(arg0=ipv4_net_u32, arg1=port_host_u16, arg2=backlog, arg3=mode)
	align 16
	tcp_listen_ex:
		do
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4
			let rv @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
			let ip @ abi.s0, port @ abi.s1, backlog @ abi.s2, mode @ abi.s3, fd @ abi.s4
			frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(sa: dar.SockAddrIn), align 16
				ip:32 = a0:32
				port:32 = a1:32
				backlog:32 = a2:32
				mode:32 = a3:32

				a0 = dar.AF_INET
				a1 = dar.SOCK_STREAM
				a2 = 0
				if_arch aarch64
					mov x16, dar.SYS_SOCKET
					svc 0x80
					b.cc .t4_sk_ok
					neg x0, x0
					.t4_sk_ok:
				elseif_arch x86_64
					mov eax, 0x2000000 | dar.SYS_SOCKET
					syscall
					jnc .t4_sk_ok
					neg rax
					.t4_sk_ok:
				end
				if rv <s 0 then
					goto .ret
				end
				fd = rv

				// Fill Darwin SockAddrIn (sin_len=16, sin_family=AF_INET)
				t0 = 0
				mem64[stack + frame.sa + 0] = t0
				mem64[stack + frame.sa + 8] = t0
				t0 = dar.SockAddrIn.SIZE
				mem8[stack + frame.sa + dar.SockAddrIn.sin_len] = t0:32
				t0 = dar.AF_INET
				mem8[stack + frame.sa + dar.SockAddrIn.sin_family] = t0:32
				t0 = port
				t0 &= 0xFF
				t0 <<= 8
				t1 = port
				t1 >>= 8
				t1 &= 0xFF
				t0 |= t1
				mem16[stack + frame.sa + dar.SockAddrIn.sin_port] = t0:32
				mem32[stack + frame.sa + dar.SockAddrIn.sin_addr] = ip:32

				a0 = fd
				addr_stack @a1, frame.sa
				a2 = dar.SockAddrIn.SIZE
				a3 = backlog
				a4 = mode
				invoke _tcp_listen_bind
				.ret:
			end
			ret
		end

	// tcp_listen6(arg0=ipv6_addr_16bytes_ptr_or_0, arg1=port_host_u16, arg2=backlog)
	align 16
	tcp_listen6:
		do
			let a3 @ abi.arg3
			a3 = 0
			tail_invoke tcp_listen6_ex
		end
		ret

	// tcp_listen6_shared(arg0=ipv6_addr_16bytes_ptr_or_0, arg1=port_host_u16, arg2=backlog)
	align 16
	tcp_listen6_shared:
		do
			let a3 @ abi.arg3
			a3 = _LISTEN_SHARE
			tail_invoke tcp_listen6_ex
		end
		ret

	// tcp_listen6_ex(arg0=ipv6_addr_16bytes_ptr_or_0, arg1=port_host_u16, arg2=backlog, arg3=mode)
	align 16
	tcp_listen6_ex:
		do
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4
			let rv @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
			let addr @ abi.s0, port @ abi.s1, backlog @ abi.s2, mode @ abi.s3, fd @ abi.s4
			frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(sa: SockAddrIn6), align 16
				addr = a0
				port:32 = a1:32
				backlog:32 = a2:32
				mode:32 = a3:32

				a0 = _AF_INET6
				a1 = dar.SOCK_STREAM
				a2 = 0
				if_arch aarch64
					mov x16, dar.SYS_SOCKET
					svc 0x80
					b.cc .t6_sk_ok
					neg x0, x0
					.t6_sk_ok:
				elseif_arch x86_64
					mov eax, 0x2000000 | dar.SYS_SOCKET
					syscall
					jnc .t6_sk_ok
					neg rax
					.t6_sk_ok:
				end
				if rv <s 0 then
					goto .ret
				end
				fd = rv

				// Fill Darwin SockAddrIn6 (sin6_len=28, sin6_family=AF_INET6)
				t0 = 0
				mem64[stack + frame.sa + 0] = t0
				mem64[stack + frame.sa + 8] = t0
				mem64[stack + frame.sa + 16] = t0
				mem32[stack + frame.sa + 24] = t0:32
				t0 = SockAddrIn6.SIZE
				mem8[stack + frame.sa + SockAddrIn6.sin6_len] = t0:32
				t0 = _AF_INET6
				mem8[stack + frame.sa + SockAddrIn6.sin6_family] = t0:32
				t0 = port
				t0 &= 0xFF
				t0 <<= 8
				t1 = port
				t1 >>= 8
				t1 &= 0xFF
				t0 |= t1
				mem16[stack + frame.sa + SockAddrIn6.sin6_port] = t0:32
				if addr ~= 0 then
					t0 = mem64[addr + 0]
					mem64[stack + frame.sa + SockAddrIn6.sin6_addr + 0] = t0
					t0 = mem64[addr + 8]
					mem64[stack + frame.sa + SockAddrIn6.sin6_addr + 8] = t0
				end

				a0 = fd
				addr_stack @a1, frame.sa
				a2 = SockAddrIn6.SIZE
				a3 = backlog
				a4 = mode
				invoke _tcp_listen_bind
				.ret:
			end
			ret
		end

	// tcp_accept_peer(arg0=listen_fd, arg1=nonblock_bool, arg2=out_peer_or_0) -> ret0=client_fd or -errno
	// Sets SO_NOSIGPIPE=1, TCP_NODELAY=1, and optional O_NONBLOCK.
	align 16
	tcp_accept_peer:
		do
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
			let rv @ abi.ret0, t0 @ abi.t0
			let fd @ abi.s0, nb @ abi.s1, peer @ abi.s2
			frame save abi.lr, abi.s0, abi.s1, abi.s2, locals(slen: u32), align 16
				fd = a0
				nb:32 = a1:32
				peer = a2
				repeat
					a0 = fd
					a1 = peer
					if peer ~= 0 then
						t0 = dar.SockAddrIn.SIZE
						mem32[stack + frame.slen] = t0:32
						addr_stack @a2, frame.slen
					else
						a2 = 0
					end
					if_arch aarch64
						mov x16, dar.SYS_ACCEPT
						svc 0x80
						b.cc .tap_ok
						neg x0, x0
						.tap_ok:
					elseif_arch x86_64
						mov eax, 0x2000000 | dar.SYS_ACCEPT
						syscall
						jnc .tap_ok
						neg rax
						.tap_ok:
					end
					t0 = -dar.EINTR
				until rv ~= t0
				if rv <s 0 then
					goto .ret
				end
				fd = rv

				// SO_NOSIGPIPE = 1
				a0 = fd
				movi @a1, dar.SOL_SOCKET
				movi @a2, _SO_NOSIGPIPE
				a3 = 1
				invoke set_sockopt

				// TCP_NODELAY = 1
				a0 = fd
				a1 = _IPPROTO_TCP
				a2 = _TCP_NODELAY
				a3 = 1
				invoke set_sockopt

				if nb:32 ~= 0 then
					a0 = fd
					a1 = 1
					invoke set_nonblock
				end
				rv = fd
				.ret:
			end
			ret
		end

	// tcp_accept(arg0=listen_fd, arg1=nonblock_bool) -> ret0=client_fd or -errno
	align 16
	tcp_accept:
		do
			let a2 @ abi.arg2
			a2 = 0
			tail_invoke tcp_accept_peer
		end

	// tcp_connect(arg0=ipv4_net_u32, arg1=port_host_u16) -> ret0=sock_fd or -errno
	// Sets SO_NOSIGPIPE=1 and TCP_NODELAY=1.
	align 16
	tcp_connect:
		do
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
			let rv @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
			let ip @ abi.s0, port @ abi.s1, fd @ abi.s2
			frame save abi.lr, abi.s0, abi.s1, abi.s2, locals(sa: dar.SockAddrIn), align 16
				ip:32 = a0:32
				port:32 = a1:32

				a0 = dar.AF_INET
				a1 = dar.SOCK_STREAM
				a2 = 0
				if_arch aarch64
					mov x16, dar.SYS_SOCKET
					svc 0x80
					b.cc .tc_sk_ok
					neg x0, x0
					.tc_sk_ok:
				elseif_arch x86_64
					mov eax, 0x2000000 | dar.SYS_SOCKET
					syscall
					jnc .tc_sk_ok
					neg rax
					.tc_sk_ok:
				end
				if rv <s 0 then
					goto .ret
				end
				fd = rv

				// SO_NOSIGPIPE = 1
				a0 = fd
				movi @a1, dar.SOL_SOCKET
				movi @a2, _SO_NOSIGPIPE
				a3 = 1
				invoke set_sockopt

				// TCP_NODELAY = 1
				a0 = fd
				a1 = _IPPROTO_TCP
				a2 = _TCP_NODELAY
				a3 = 1
				invoke set_sockopt

				t0 = 0
				mem64[stack + frame.sa + 0] = t0
				mem64[stack + frame.sa + 8] = t0
				t0 = dar.SockAddrIn.SIZE
				mem8[stack + frame.sa + dar.SockAddrIn.sin_len] = t0:32
				t0 = dar.AF_INET
				mem8[stack + frame.sa + dar.SockAddrIn.sin_family] = t0:32
				t0 = port
				t0 &= 0xFF
				t0 <<= 8
				t1 = port
				t1 >>= 8
				t1 &= 0xFF
				t0 |= t1
				mem16[stack + frame.sa + dar.SockAddrIn.sin_port] = t0:32
				mem32[stack + frame.sa + dar.SockAddrIn.sin_addr] = ip:32

				repeat
					a0 = fd
					addr_stack @a1, frame.sa
					a2 = dar.SockAddrIn.SIZE
					if_arch aarch64
						mov x16, dar.SYS_CONNECT
						svc 0x80
						b.cc .tc_cn_ok
						neg x0, x0
						.tc_cn_ok:
					elseif_arch x86_64
						mov eax, 0x2000000 | dar.SYS_CONNECT
						syscall
						jnc .tc_cn_ok
						neg rax
						.tc_cn_ok:
					end
					t0 = -dar.EINTR
				until rv ~= t0
				if rv <s 0 then
					goto .fail_close
				end

				rv = fd
				goto .ret
				.fail_close:
				ip = rv
				a0 = fd
				invoke close
				rv = ip
				.ret:
			end
			ret
		end

	// tcp_connect_nonblock(arg0=ipv4_net_u32, arg1=port_host_u16) -> ret0=fd (>=0 on immediate or EINPROGRESS) or -errno
	align 16
	tcp_connect_nonblock:
		do
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
			let rv @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
			let ip @ abi.s0, port @ abi.s1, fd @ abi.s2
			frame save abi.lr, abi.s0, abi.s1, abi.s2, locals(sa: dar.SockAddrIn), align 16
				ip:32 = a0:32
				port:32 = a1:32

				a0 = dar.AF_INET
				a1 = dar.SOCK_STREAM
				a2 = 0
				if_arch aarch64
					mov x16, dar.SYS_SOCKET
					svc 0x80
					b.cc .tcn_sk_ok
					neg x0, x0
					.tcn_sk_ok:
				elseif_arch x86_64
					mov eax, 0x2000000 | dar.SYS_SOCKET
					syscall
					jnc .tcn_sk_ok
					neg rax
					.tcn_sk_ok:
				end
				if rv <s 0 then
					goto .ret
				end
				fd = rv

				// SO_NOSIGPIPE = 1
				a0 = fd
				movi @a1, dar.SOL_SOCKET
				movi @a2, _SO_NOSIGPIPE
				a3 = 1
				invoke set_sockopt

				// TCP_NODELAY = 1
				a0 = fd
				a1 = _IPPROTO_TCP
				a2 = _TCP_NODELAY
				a3 = 1
				invoke set_sockopt

				// Set non-blocking before connect
				a0 = fd
				a1 = 1
				invoke set_nonblock
				if rv <s 0 then
					goto .fail_close
				end

				t0 = 0
				mem64[stack + frame.sa + 0] = t0
				mem64[stack + frame.sa + 8] = t0
				t0 = dar.SockAddrIn.SIZE
				mem8[stack + frame.sa + dar.SockAddrIn.sin_len] = t0:32
				t0 = dar.AF_INET
				mem8[stack + frame.sa + dar.SockAddrIn.sin_family] = t0:32
				t0 = port
				t0 &= 0xFF
				t0 <<= 8
				t1 = port
				t1 >>= 8
				t1 &= 0xFF
				t0 |= t1
				mem16[stack + frame.sa + dar.SockAddrIn.sin_port] = t0:32
				mem32[stack + frame.sa + dar.SockAddrIn.sin_addr] = ip:32

				a0 = fd
				addr_stack @a1, frame.sa
				a2 = dar.SockAddrIn.SIZE
				if_arch aarch64
					mov x16, dar.SYS_CONNECT
					svc 0x80
					b.cc .tcn_cn_ok
					neg x0, x0
					.tcn_cn_ok:
				elseif_arch x86_64
					mov eax, 0x2000000 | dar.SYS_CONNECT
					syscall
					jnc .tcn_cn_ok
					neg rax
					.tcn_cn_ok:
				end
				if rv == 0 then
					rv = fd
					goto .ret
				end
				t0 = -_EINPROGRESS
				if rv == t0 then
					rv = fd
					goto .ret
				end
				t0 = -dar.EINTR
				if rv == t0 then
					rv = fd
					goto .ret
				end

				.fail_close:
				ip = rv
				a0 = fd
				invoke close
				rv = ip
				.ret:
			end
			ret
		end

	// send_all(arg0=fd, arg1=buf, arg2=len) -> ret0=total_sent or -errno
	align 16
	send_all:
		do
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
			let a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
			let rv @ abi.ret0, t0 @ abi.t0
			let fd @ abi.s0, cur @ abi.s1, rem @ abi.s2, total @ abi.s3
			frame save abi.s0, abi.s1, abi.s2, abi.s3, align 16
				fd = a0
				cur = a1
				rem = a2
				total = a2
				while rem ~= 0 do
					a0 = fd
					a1 = cur
					a2 = rem
					a3 = 0
					a4 = 0
					a5 = 0
					if_arch aarch64
						mov x16, dar.SYS_SENDTO
						svc 0x80
						b.cc .sa_ok
						neg x0, x0
						.sa_ok:
					elseif_arch x86_64
						xor r10d, r10d
						mov eax, 0x2000000 | dar.SYS_SENDTO
						syscall
						jnc .sa_ok
						neg rax
						.sa_ok:
					end
					if rv >s 0 then
						cur += rv
						rem -= rv
					else
						if rv == 0 then
							rv = -dar.EIO
							goto .ret
						end
						t0 = -dar.EINTR
						if rv ~= t0 then
							goto .ret
						end
					end
				end
				rv = total
				.ret:
			end
			ret
		end

	// send_some(arg0=fd, arg1=buf, arg2=len) -> ret0=bytes_sent or -errno (single nonblock-safe attempt)
	align 16
	send_some:
		do
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
			let a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
			let rv @ abi.ret0, t0 @ abi.t0
			let fd @ abi.s0, buf @ abi.s1, len @ abi.s2
			frame save abi.s0, abi.s1, abi.s2, align 16
				fd = a0
				buf = a1
				len = a2
				repeat
					a0 = fd
					a1 = buf
					a2 = len
					a3 = 0
					a4 = 0
					a5 = 0
					if_arch aarch64
						mov x16, dar.SYS_SENDTO
						svc 0x80
						b.cc .ss_ok
						neg x0, x0
						.ss_ok:
					elseif_arch x86_64
						xor r10d, r10d
						mov eax, 0x2000000 | dar.SYS_SENDTO
						syscall
						jnc .ss_ok
						neg rax
						.ss_ok:
					end
					t0 = -dar.EINTR
				until rv ~= t0
			end
			ret
		end

	// recv_some(arg0=fd, arg1=buf, arg2=len) -> ret0=bytes_read (0=EOF) or -errno
	align 16
	recv_some:
		do
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
			let a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
			let rv @ abi.ret0, t0 @ abi.t0
			let fd @ abi.s0, buf @ abi.s1, len @ abi.s2
			frame save abi.s0, abi.s1, abi.s2, align 16
				fd = a0
				buf = a1
				len = a2
				repeat
					a0 = fd
					a1 = buf
					a2 = len
					a3 = 0
					a4 = 0
					a5 = 0
					if_arch aarch64
						mov x16, dar.SYS_RECVFROM
						svc 0x80
						b.cc .rs_ok
						neg x0, x0
						.rs_ok:
					elseif_arch x86_64
						xor r10d, r10d
						mov eax, 0x2000000 | dar.SYS_RECVFROM
						syscall
						jnc .rs_ok
						neg rax
						.rs_ok:
					end
					t0 = -dar.EINTR
				until rv ~= t0
			end
			ret
		end

	// udp_socket() -> ret0=fd or -errno
	align 16
	udp_socket:
		do
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
			a0 = dar.AF_INET
			a1 = dar.SOCK_DGRAM
			a2 = 0
			if_arch aarch64
				mov x16, dar.SYS_SOCKET
				svc 0x80
				b.cc .us_ok
				neg x0, x0
				.us_ok:
			elseif_arch x86_64
				mov eax, 0x2000000 | dar.SYS_SOCKET
				syscall
				jnc .us_ok
				neg rax
				.us_ok:
			end
			ret
		end

	// udp_bind(arg0=sock, arg1=ipv4_net_u32, arg2=port_host_u16) -> ret0=0 or -errno
	align 16
	udp_bind:
		do
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
			let t0 @ abi.t0, t1 @ abi.t1
			frame locals(sa: dar.SockAddrIn), align 16
				t0 = 0
				mem64[stack + frame.sa + 0] = t0
				mem64[stack + frame.sa + 8] = t0
				t0 = dar.SockAddrIn.SIZE
				mem8[stack + frame.sa + dar.SockAddrIn.sin_len] = t0:32
				t0 = dar.AF_INET
				mem8[stack + frame.sa + dar.SockAddrIn.sin_family] = t0:32
				t0 = a2
				t0 &= 0xFF
				t0 <<= 8
				t1 = a2
				t1 >>= 8
				t1 &= 0xFF
				t0 |= t1
				mem16[stack + frame.sa + dar.SockAddrIn.sin_port] = t0:32
				mem32[stack + frame.sa + dar.SockAddrIn.sin_addr] = a1:32
				addr_stack @a1, frame.sa
				a2 = dar.SockAddrIn.SIZE
				if_arch aarch64
					mov x16, dar.SYS_BIND
					svc 0x80
					b.cc .ub_ok
					neg x0, x0
					.ub_ok:
				elseif_arch x86_64
					mov eax, 0x2000000 | dar.SYS_BIND
					syscall
					jnc .ub_ok
					neg rax
					.ub_ok:
				end
			end
			ret
		end

	// udp_connect(arg0=sock, arg1=ipv4_net_u32, arg2=port_host_u16) -> ret0=0 or -errno
	align 16
	udp_connect:
		do
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
			let rv @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
			let fd @ abi.s0
			frame save abi.s0, locals(sa: dar.SockAddrIn), align 16
				fd = a0
				t0 = 0
				mem64[stack + frame.sa + 0] = t0
				mem64[stack + frame.sa + 8] = t0
				t0 = dar.SockAddrIn.SIZE
				mem8[stack + frame.sa + dar.SockAddrIn.sin_len] = t0:32
				t0 = dar.AF_INET
				mem8[stack + frame.sa + dar.SockAddrIn.sin_family] = t0:32
				t0 = a2
				t0 &= 0xFF
				t0 <<= 8
				t1 = a2
				t1 >>= 8
				t1 &= 0xFF
				t0 |= t1
				mem16[stack + frame.sa + dar.SockAddrIn.sin_port] = t0:32
				mem32[stack + frame.sa + dar.SockAddrIn.sin_addr] = a1:32
				repeat
					a0 = fd
					addr_stack @a1, frame.sa
					a2 = dar.SockAddrIn.SIZE
					if_arch aarch64
						mov x16, dar.SYS_CONNECT
						svc 0x80
						b.cc .uc_ok
						neg x0, x0
						.uc_ok:
					elseif_arch x86_64
						mov eax, 0x2000000 | dar.SYS_CONNECT
						syscall
						jnc .uc_ok
						neg rax
						.uc_ok:
					end
					t0 = -dar.EINTR
				until rv ~= t0
			end
			ret
		end

	// udp_sendto(arg0=sock, arg1=buf, arg2=len, arg3=SockAddrIn*) -> ret0=bytes_sent or -errno
	align 16
	udp_sendto:
		do
			let retry @ abi.arg4
			retry = 1
			tail_invoke _udp_sendto
		end

	_udp_sendto:
		do
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
			let a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
			let rv @ abi.ret0, t0 @ abi.t0
			let fd @ abi.s0, buf @ abi.s1, len @ abi.s2, dst @ abi.s3
			frame save abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
				let retry @ abi.s4
				retry = a4
				fd = a0
				buf = a1
				len = a2
				dst = a3
				repeat
					a0 = fd
					a1 = buf
					a2 = len
					a3 = 0
					a4 = dst
					a5 = dar.SockAddrIn.SIZE
					if_arch aarch64
						mov x16, dar.SYS_SENDTO
						svc 0x80
						b.cc .ust_ok
						neg x0, x0
						.ust_ok:
					elseif_arch x86_64
						xor r10d, r10d
						mov eax, 0x2000000 | dar.SYS_SENDTO
						syscall
						jnc .ust_ok
						neg rax
						.ust_ok:
					end
					if retry == 0 then
						break
					end
					t0 = -dar.EINTR
				until rv ~= t0
			end
			ret
		end

	// udp_recvfrom(arg0=sock, arg1=buf, arg2=len, arg3=SockAddrIn*_or_0) -> ret0=bytes_read or -errno
	align 16
	udp_recvfrom:
		do
			let retry @ abi.arg4
			retry = 1
			tail_invoke _udp_recvfrom
		end

	_udp_recvfrom:
		do
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
			let a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
			let rv @ abi.ret0, t0 @ abi.t0
			let fd @ abi.s0, buf @ abi.s1, len @ abi.s2, src @ abi.s3
			frame save abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(slen: u32), align 16
				let retry @ abi.s4
				retry = a4
				fd = a0
				buf = a1
				len = a2
				src = a3
				repeat
					a0 = fd
					a1 = buf
					a2 = len
					a3 = 0
					a4 = src
					if a4 ~= 0 then
						t0 = dar.SockAddrIn.SIZE
						mem32[stack + frame.slen] = t0:32
						addr_stack @a5, frame.slen
					else
						a5 = 0
					end
					if_arch aarch64
						mov x16, dar.SYS_RECVFROM
						svc 0x80
						b.cc .urf_ok
						neg x0, x0
						.urf_ok:
					elseif_arch x86_64
						xor r10d, r10d
						mov eax, 0x2000000 | dar.SYS_RECVFROM
						syscall
						jnc .urf_ok
						neg rax
						.urf_ok:
					end
					if retry == 0 then
						break
					end
					t0 = -dar.EINTR
				until rv ~= t0
			end
			ret
		end

	// udp_socket6() -> ret0=fd or -errno (AF_INET6, IPV6_V6ONLY=1)
	align 16
	udp_socket6:
		do
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
			let rv @ abi.ret0, t0 @ abi.t0
			let fd @ abi.s0, err @ abi.s1
			frame save abi.lr, abi.s0, abi.s1, align 16
				a0 = _AF_INET6
				a1 = dar.SOCK_DGRAM
				a2 = 0
				if_arch aarch64
					mov x16, dar.SYS_SOCKET
					svc 0x80
					b.cc .us6a_ok
					neg x0, x0
					.us6a_ok:
				elseif_arch x86_64
					mov eax, 0x2000000 | dar.SYS_SOCKET
					syscall
					jnc .us6a_ok
					neg rax
					.us6a_ok:
				end
				if rv <s 0 then
					goto .ret
				end
				fd = rv
				a0 = fd
				a1 = _IPPROTO_IPV6
				a2 = _IPV6_V6ONLY
				a3 = 1
				invoke set_sockopt
				if rv <s 0 then
					err = rv
					a0 = fd
					invoke close
					rv = err
					goto .ret
				end
				rv = fd
				.ret:
			end
			ret
		end

	// udp_socket6_dual() -> ret0=fd or -errno (AF_INET6, IPV6_V6ONLY=0)
	align 16
	udp_socket6_dual:
		do
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
			let rv @ abi.ret0, t0 @ abi.t0
			let fd @ abi.s0, err @ abi.s1
			frame save abi.lr, abi.s0, abi.s1, align 16
				a0 = _AF_INET6
				a1 = dar.SOCK_DGRAM
				a2 = 0
				if_arch aarch64
					mov x16, dar.SYS_SOCKET
					svc 0x80
					b.cc .us6d_ok
					neg x0, x0
					.us6d_ok:
				elseif_arch x86_64
					mov eax, 0x2000000 | dar.SYS_SOCKET
					syscall
					jnc .us6d_ok
					neg rax
					.us6d_ok:
				end
				if rv <s 0 then
					goto .ret
				end
				fd = rv
				a0 = fd
				a1 = _IPPROTO_IPV6
				a2 = _IPV6_V6ONLY
				a3 = 0
				invoke set_sockopt
				if rv <s 0 then
					err = rv
					a0 = fd
					invoke close
					rv = err
					goto .ret
				end
				rv = fd
				.ret:
			end
			ret
		end

	// udp_bind6(arg0=sock, arg1=ipv6_addr_16bytes_ptr_or_0, arg2=port_host_u16) -> ret0=0 or -errno
	align 16
	udp_bind6:
		do
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
			let rv @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
			frame locals(sa: SockAddrIn6), align 16
				t0 = 0
				mem64[stack + frame.sa + 0] = t0
				mem64[stack + frame.sa + 8] = t0
				mem64[stack + frame.sa + 16] = t0
				mem32[stack + frame.sa + 24] = t0:32
				t0 = SockAddrIn6.SIZE
				mem8[stack + frame.sa + SockAddrIn6.sin6_len] = t0:32
				t0 = _AF_INET6
				mem8[stack + frame.sa + SockAddrIn6.sin6_family] = t0:32
				t0 = a2
				t0 &= 0xFF
				t0 <<= 8
				t1 = a2
				t1 >>= 8
				t1 &= 0xFF
				t0 |= t1
				mem16[stack + frame.sa + SockAddrIn6.sin6_port] = t0:32
				if a1 ~= 0 then
					t0 = mem64[a1 + 0]
					mem64[stack + frame.sa + SockAddrIn6.sin6_addr + 0] = t0
					t0 = mem64[a1 + 8]
					mem64[stack + frame.sa + SockAddrIn6.sin6_addr + 8] = t0
				end
				addr_stack @a1, frame.sa
				a2 = SockAddrIn6.SIZE
				if_arch aarch64
					mov x16, dar.SYS_BIND
					svc 0x80
					b.cc .ub6_ok
					neg x0, x0
					.ub6_ok:
				elseif_arch x86_64
					mov eax, 0x2000000 | dar.SYS_BIND
					syscall
					jnc .ub6_ok
					neg rax
					.ub6_ok:
				end
			end
			ret
		end

	// udp_connect6(arg0=sock, arg1=ipv6_addr_16bytes_ptr_or_0, arg2=port_host_u16) -> ret0=0 or -errno
	align 16
	udp_connect6:
		do
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
			let rv @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
			let fd @ abi.s0, addr @ abi.s1
			frame save abi.s0, abi.s1, locals(sa: SockAddrIn6), align 16
				fd = a0
				addr = a1
				t0 = 0
				mem64[stack + frame.sa + 0] = t0
				mem64[stack + frame.sa + 8] = t0
				mem64[stack + frame.sa + 16] = t0
				mem32[stack + frame.sa + 24] = t0:32
				t0 = SockAddrIn6.SIZE
				mem8[stack + frame.sa + SockAddrIn6.sin6_len] = t0:32
				t0 = _AF_INET6
				mem8[stack + frame.sa + SockAddrIn6.sin6_family] = t0:32
				t0 = a2
				t0 &= 0xFF
				t0 <<= 8
				t1 = a2
				t1 >>= 8
				t1 &= 0xFF
				t0 |= t1
				mem16[stack + frame.sa + SockAddrIn6.sin6_port] = t0:32
				if addr ~= 0 then
					t0 = mem64[addr + 0]
					mem64[stack + frame.sa + SockAddrIn6.sin6_addr + 0] = t0
					t0 = mem64[addr + 8]
					mem64[stack + frame.sa + SockAddrIn6.sin6_addr + 8] = t0
				end
				repeat
					a0 = fd
					addr_stack @a1, frame.sa
					a2 = SockAddrIn6.SIZE
					if_arch aarch64
						mov x16, dar.SYS_CONNECT
						svc 0x80
						b.cc .uc6_ok
						neg x0, x0
						.uc6_ok:
					elseif_arch x86_64
						mov eax, 0x2000000 | dar.SYS_CONNECT
						syscall
						jnc .uc6_ok
						neg rax
						.uc6_ok:
					end
					t0 = -dar.EINTR
				until rv ~= t0
			end
			ret
		end

	// udp_sendto6(arg0=sock, arg1=buf, arg2=len, arg3=SockAddrIn6*) -> ret0=bytes_sent or -errno
	align 16
	udp_sendto6:
		do
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
			let a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
			let rv @ abi.ret0, t0 @ abi.t0
			let fd @ abi.s0, buf @ abi.s1, len @ abi.s2, dst @ abi.s3
			frame save abi.s0, abi.s1, abi.s2, abi.s3, align 16
				fd = a0
				buf = a1
				len = a2
				dst = a3
				repeat
					a0 = fd
					a1 = buf
					a2 = len
					a3 = 0
					a4 = dst
					a5 = SockAddrIn6.SIZE
					if_arch aarch64
						mov x16, dar.SYS_SENDTO
						svc 0x80
						b.cc .ust6_ok
						neg x0, x0
						.ust6_ok:
					elseif_arch x86_64
						xor r10d, r10d
						mov eax, 0x2000000 | dar.SYS_SENDTO
						syscall
						jnc .ust6_ok
						neg rax
						.ust6_ok:
					end
					t0 = -dar.EINTR
				until rv ~= t0
			end
			ret
		end

	// udp_recvfrom6(arg0=sock, arg1=buf, arg2=len, arg3=SockAddrIn6*_or_0) -> ret0=bytes_read or -errno
	align 16
	udp_recvfrom6:
		do
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
			let a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
			let rv @ abi.ret0, t0 @ abi.t0
			let fd @ abi.s0, buf @ abi.s1, len @ abi.s2, src @ abi.s3
			frame save abi.s0, abi.s1, abi.s2, abi.s3, locals(slen: u32), align 16
				fd = a0
				buf = a1
				len = a2
				src = a3
				repeat
					a0 = fd
					a1 = buf
					a2 = len
					a3 = 0
					a4 = src
					if a4 ~= 0 then
						t0 = SockAddrIn6.SIZE
						mem32[stack + frame.slen] = t0:32
						addr_stack @a5, frame.slen
					else
						a5 = 0
					end
					if_arch aarch64
						mov x16, dar.SYS_RECVFROM
						svc 0x80
						b.cc .urf6_ok
						neg x0, x0
						.urf6_ok:
					elseif_arch x86_64
						xor r10d, r10d
						mov eax, 0x2000000 | dar.SYS_RECVFROM
						syscall
						jnc .urf6_ok
						neg rax
						.urf6_ok:
					end
					t0 = -dar.EINTR
				until rv ~= t0
			end
			ret
		end

	// shutdown(arg0=sock, arg1=how) -> ret0=0 or -errno
	align 16
	shutdown:
		do
			if_arch aarch64
				mov x16, dar.SYS_SHUTDOWN
				svc 0x80
				b.cc .sh_ok
				neg x0, x0
				.sh_ok:
			elseif_arch x86_64
				mov eax, 0x2000000 | dar.SYS_SHUTDOWN
				syscall
				jnc .sh_ok
				neg rax
				.sh_ok:
			end
			ret
		end

	// close(arg0=sock) -> ret0=0 or -errno
	align 16
	close:
		do
			if_arch aarch64
				mov x16, dar.SYS_CLOSE
				svc 0x80
				b.cc .cl_ok
				neg x0, x0
				.cl_ok:
			elseif_arch x86_64
				mov eax, 0x2000000 | dar.SYS_CLOSE
				syscall
				jnc .cl_ok
				neg rax
				.cl_ok:
			end
			ret
		end

	_s_etc_hosts:       byte "/etc/hosts", 0
	_s_etc_resolv:      byte "/etc/resolv.conf", 0

	// _net_parse_ipv4(arg0=str, arg1=len) -> ret0 = net-order u32 (byte0 in low bits) or -1
	align 16
	_net_parse_ipv4:
		do
			let retv @ abi.ret0
			let sptr @ abi.arg0, slen @ abi.arg1
			let pos @ abi.arg2, oct @ abi.arg3, res @ abi.arg4
			let val @ abi.arg5, digs @ abi.t0, chv @ abi.t1

			pos = 0
			oct = 0
			res = 0

			while oct <u 4 do
				if pos >=u slen then
					retv = -1
					ret
				end
				val = 0
				digs = 0
				while pos <u slen do
					chv = mem8[sptr + pos]
					if chv == '.' then
						break
					end
					if chv <u '0' then
						retv = -1
						ret
					end
					chv -= '0'
					if chv >u 9 then
						retv = -1
						ret
					end
					val <<= 1
					chv += val
					val <<= 2
					val += chv
					if val >u 255 then
						retv = -1
						ret
					end
					digs += 1
					if digs >u 3 then
						retv = -1
						ret
					end
					pos += 1
				end
				if digs == 0 then
					retv = -1
					ret
				end

				match oct
					when 1 then
						val <<= 8
					when 2 then
						val <<= 16
					when 3 then
						val <<= 24
				end
				res |= val
				oct += 1
				if oct <u 4 then
					if pos >=u slen then
						retv = -1
						ret
					end
					chv = mem8[sptr + pos]
					if chv ~= '.' then
						retv = -1
						ret
					end
					pos += 1
				end
			end

			if pos ~= slen then
				retv = -1
				ret
			end
			retv = res
			ret
		end

	// _net_dns_query_a(arg0=out, arg1=cap, arg2=txid_u16, arg3=host_cstr) -> ret0 = pkt_len or -1
	align 16
	_net_dns_query_a:
		do
			let retv @ abi.ret0
			let out @ abi.arg0, cap @ abi.arg1, txid @ abi.arg2, host @ abi.arg3
			let out_pos @ abi.arg2, in_pos @ abi.arg4, lbl_pos @ abi.arg5
			let lbl_len @ abi.t0, cur @ abi.t1

			if cap <u 20 then
				retv = -1
				ret
			end

			cur = txid
			cur >>= 8
			mem8[out + 0] = cur
			mem8[out + 1] = txid
			cur = 1
			mem8[out + 2] = cur
			cur = 0
			mem8[out + 3] = cur
			mem8[out + 4] = cur
			lbl_len = 1
			mem8[out + 5] = lbl_len
			mem32[out + 6] = cur
			mem16[out + 10] = cur

			out_pos = 12
			in_pos = 0

			while cur == cur do
				cur = mem8[host + in_pos]
				if cur == 0 then
					break
				end
				lbl_pos = out_pos
				out_pos += 1
				lbl_len = 0
				while cur == cur do
					cur = mem8[host + in_pos]
					if cur == 0 then
						break
					end
					if cur == '.' then
						in_pos += 1
						break
					end
					if lbl_len >=u 63 then
						retv = -1
						ret
					end
					cur = out_pos
					cur += 6
					if cur >u cap then
						retv = -1
						ret
					end
					cur = mem8[host + in_pos]
					mem8[out + out_pos] = cur
					out_pos += 1
					in_pos += 1
					lbl_len += 1
				end
				if lbl_len == 0 then
					retv = -1
					ret
				end
				mem8[out + lbl_pos] = lbl_len
			end

			cur = out_pos
			cur += 5
			if cur >u cap then
				retv = -1
				ret
			end
			lbl_len = 0
			mem8[out + out_pos] = lbl_len
			lbl_pos = out
			lbl_pos += out_pos
			mem8[lbl_pos + 1] = lbl_len
			cur = 1
			mem8[lbl_pos + 2] = cur
			mem8[lbl_pos + 3] = lbl_len
			mem8[lbl_pos + 4] = cur
			out_pos += 5
			retv = out_pos
			ret
		end

	// _net_dns_resp_a(arg0=pkt, arg1=pkt_len, arg2=expected_txid_u16) -> ret0 = net-order IPv4 u32 or -1
	align 16
	_net_dns_resp_a:
		do
			let retv @ abi.ret0
			let pkt @ abi.arg0, pkt_len @ abi.arg1, txid @ abi.arg2
			let pos @ abi.arg2, qdcount @ abi.arg3, ancount @ abi.arg4
			let tmp0 @ abi.arg5, tmp1 @ abi.t0, tmp2 @ abi.t1

			if pkt_len <u 12 then
				retv = -1
				ret
			end

			tmp0 = mem8[pkt + 0]
			tmp0 <<= 8
			tmp1 = mem8[pkt + 1]
			tmp0 |= tmp1
			tmp2 = txid
			tmp2 &= 0xffff
			if tmp0 ~= tmp2 then
				retv = -1
				ret
			end

			tmp0 = mem8[pkt + 2]
			tmp0 &= 0x80
			if tmp0 == 0 then
				retv = -1
				ret
			end
			tmp0 = mem8[pkt + 3]
			tmp0 &= 0x0f
			if tmp0 ~= 0 then
				retv = -1
				ret
			end

			qdcount = mem8[pkt + 4]
			qdcount <<= 8
			tmp0 = mem8[pkt + 5]
			qdcount |= tmp0
			ancount = mem8[pkt + 6]
			ancount <<= 8
			tmp0 = mem8[pkt + 7]
			ancount |= tmp0
			if ancount == 0 then
				retv = -1
				ret
			end

			pos = 12

			while qdcount ~= 0 do
				while pos == pos do
					if pos >=u pkt_len then
						retv = -1
						ret
					end
					tmp0 = mem8[pkt + pos]
					if tmp0 == 0 then
						pos += 1
						break
					end
					tmp1 = tmp0
					tmp1 &= 0xc0
					if tmp1 == 0xc0 then
						pos += 2
						break
					end
					pos += 1
					pos += tmp0
				end
				pos += 4
				if pos >u pkt_len then
					retv = -1
					ret
				end
				qdcount -= 1
			end

			while ancount ~= 0 do
				while pos == pos do
					if pos >=u pkt_len then
						retv = -1
						ret
					end
					tmp0 = mem8[pkt + pos]
					if tmp0 == 0 then
						pos += 1
						break
					end
					tmp1 = tmp0
					tmp1 &= 0xc0
					if tmp1 == 0xc0 then
						pos += 2
						break
					end
					pos += 1
					pos += tmp0
				end

				tmp0 = pos
				tmp0 += 10
				if tmp0 >u pkt_len then
					retv = -1
					ret
				end

				qdcount = pkt
				qdcount += pos
				tmp0 = mem8[qdcount + 0]
				tmp0 <<= 8
				tmp1 = mem8[qdcount + 1]
				tmp0 |= tmp1

				tmp1 = mem8[qdcount + 8]
				tmp1 <<= 8
				tmp2 = mem8[qdcount + 9]
				tmp1 |= tmp2

				pos += 10
				tmp2 = pos
				tmp2 += tmp1
				if tmp2 >u pkt_len then
					retv = -1
					ret
				end
				if tmp0 == 1 then
					if tmp1 == 4 then
						tmp0 = mem32[pkt + pos]
						retv = tmp0
						ret
					end
				end
				pos = tmp2
				ancount -= 1
			end

			retv = -1
			ret
		end

	// _lookup_hosts(arg0=host_cstr, arg1=host_len) -> ret0=net-order IPv4 u32 or -1
	align 16
	_lookup_hosts:
		do
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
			let rv @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
			let host @ abi.s0, hlen @ abi.s1, pos @ abi.s2, nread @ abi.s3, line_end @ abi.s4
			frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(buf: u8[3072], ip_val: u64), align 16
				host = a0
				hlen = a1
				if hlen == 0 then
					rv = -1
					goto .ret
				end

				a0 = dar.AT_FDCWD
				addr.near @a1, _s_etc_hosts
				a2 = dar.O_RDONLY
				a3 = 0
				if_arch aarch64
					mov x16, dar.SYS_OPENAT
					svc 0x80
					b.cc .lh_op_ok
					neg x0, x0
					.lh_op_ok:
				elseif_arch x86_64
					xor r10d, r10d
					mov eax, 0x2000000 | dar.SYS_OPENAT
					syscall
					jnc .lh_op_ok
					neg rax
					.lh_op_ok:
				end
				if rv <s 0 then
					rv = -1
					goto .ret
				end
				pos = rv

				a0 = pos
				addr_stack @a1, frame.buf
				a2 = 3072
				if_arch aarch64
					mov x16, dar.SYS_READ
					svc 0x80
					b.cc .lh_rd_ok
					neg x0, x0
					.lh_rd_ok:
				elseif_arch x86_64
					mov eax, 0x2000000 | dar.SYS_READ
					syscall
					jnc .lh_rd_ok
					neg rax
					.lh_rd_ok:
				end
				nread = rv
				a0 = pos
				invoke close
				if nread <=s 0 then
					rv = -1
					goto .ret
				end

				pos = 0
				while pos <u nread do
					addr_stack @a4, frame.buf
					line_end = pos
					while line_end <u nread do
						t0:32 = mem8[a4 + line_end]
						if t0:32 == 10 then
							break
						end
						line_end += 1
					end

					while pos <u line_end do
						t0:32 = mem8[a4 + pos]
						if t0:32 ~= ' ' then
							if t0:32 ~= 9 then
								break
							end
						end
						pos += 1
					end

					if pos <u line_end then
						t0:32 = mem8[a4 + pos]
						if t0:32 ~= '#' then
							if t0:32 ~= 13 then
								a3 = pos
								while a3 <u line_end do
									t0:32 = mem8[a4 + a3]
									if t0:32 == ' ' then
										break
									end
									if t0:32 == 9 then
										break
									end
									if t0:32 == '#' then
										break
									end
									if t0:32 == 13 then
										break
									end
									a3 += 1
								end
								a0 = a4
								a0 += pos
								a1 = a3
								a1 -= pos
								pos = a3
								invoke _net_parse_ipv4
								if rv >=s 0 then
									mem64[stack + frame.ip_val] = rv
									addr_stack @a4, frame.buf
									while pos <u line_end do
										while pos <u line_end do
											t0:32 = mem8[a4 + pos]
											if t0:32 ~= ' ' then
												if t0:32 ~= 9 then
													break
												end
											end
											pos += 1
										end
										if pos >=u line_end then
											break
										end
										t0:32 = mem8[a4 + pos]
										if t0:32 == '#' then
											break
										end
										if t0:32 == 13 then
											break
										end
										a3 = pos
										while a3 <u line_end do
											t0:32 = mem8[a4 + a3]
											if t0:32 == ' ' then
												break
											end
											if t0:32 == 9 then
												break
											end
											if t0:32 == '#' then
												break
											end
											if t0:32 == 13 then
												break
											end
											a3 += 1
										end
										a1 = a3
										a1 -= pos
										if a1 == hlen then
											a2 = 0
											a5 = 1
											while a2 <u hlen do
												a0 = pos
												a0 += a2
												t0:32 = mem8[a4 + a0]
												if t0:32 >=u 'A' then
													if t0:32 <=u 'Z' then
														t0 |= 0x20
													end
												end
												t1:32 = mem8[host + a2]
												if t1:32 >=u 'A' then
													if t1:32 <=u 'Z' then
														t1 |= 0x20
													end
												end
												if t0:32 ~= t1:32 then
													a5 = 0
													break
												end
												a2 += 1
											end
											if a5 == 1 then
												rv = mem64[stack + frame.ip_val]
												goto .ret
											end
										end
										pos = a3
									end
								end
							end
						end
					end
					pos = line_end
					pos += 1
				end

				rv = -1
				.ret:
			end
			ret
		end

	// _read_resolv_ns() -> ret0=net-order IPv4 u32 from /etc/resolv.conf or fallback 1.1.1.1 (0x01010101)
	align 16
	_read_resolv_ns:
		do
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4
			let rv @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
			let pos @ abi.s0, nread @ abi.s1, line_end @ abi.s2
			frame save abi.lr, abi.s0, abi.s1, abi.s2, locals(buf: u8[1024]), align 16
				a0 = dar.AT_FDCWD
				addr.near @a1, _s_etc_resolv
				a2 = dar.O_RDONLY
				a3 = 0
				if_arch aarch64
					mov x16, dar.SYS_OPENAT
					svc 0x80
					b.cc .rn_op_ok
					neg x0, x0
					.rn_op_ok:
				elseif_arch x86_64
					xor r10d, r10d
					mov eax, 0x2000000 | dar.SYS_OPENAT
					syscall
					jnc .rn_op_ok
					neg rax
					.rn_op_ok:
				end
				if rv <s 0 then
					goto .fallback
				end
				pos = rv

				a0 = pos
				addr_stack @a1, frame.buf
				a2 = 1024
				if_arch aarch64
					mov x16, dar.SYS_READ
					svc 0x80
					b.cc .rn_rd_ok
					neg x0, x0
					.rn_rd_ok:
				elseif_arch x86_64
					mov eax, 0x2000000 | dar.SYS_READ
					syscall
					jnc .rn_rd_ok
					neg rax
					.rn_rd_ok:
				end
				nread = rv
				a0 = pos
				invoke close
				if nread <=s 0 then
					goto .fallback
				end

				pos = 0
				while pos <u nread do
					addr_stack @a4, frame.buf
					line_end = pos
					while line_end <u nread do
						t0:32 = mem8[a4 + line_end]
						if t0:32 == 10 then
							break
						end
						line_end += 1
					end

					while pos <u line_end do
						t0:32 = mem8[a4 + pos]
						if t0:32 ~= ' ' then
							if t0:32 ~= 9 then
								break
							end
						end
						pos += 1
					end

					a3 = line_end
					a3 -= pos
					if a3 >u 10 then
						a0 = a4
						a0 += pos
						t0:32 = mem32[a0 + 0]
						movi @t1, 0x656d616e            // "name"
						if t0:32 == t1:32 then
							t0:32 = mem32[a0 + 4]
							movi @t1, 0x76726573        // "serv"
							if t0:32 == t1:32 then
								t0:32 = mem16[a0 + 8]
								movi @t1, 0x7265        // "er"
								if t0:32 == t1:32 then
									t0:32 = mem8[a0 + 10]
									if t0:32 == ' ' then
										pos += 11
										goto .parse_ns
									end
									if t0:32 == 9 then
										pos += 11
										goto .parse_ns
									end
								end
							end
						end
					end
					goto .next_line

					.parse_ns:
					while pos <u line_end do
						t0:32 = mem8[a4 + pos]
						if t0:32 ~= ' ' then
							if t0:32 ~= 9 then
								break
							end
						end
						pos += 1
					end
					a3 = pos
					while a3 <u line_end do
						t0:32 = mem8[a4 + a3]
						if t0:32 == ' ' then
							break
						end
						if t0:32 == 9 then
							break
						end
						if t0:32 == '#' then
							break
						end
						if t0:32 == 13 then
							break
						end
						a3 += 1
					end
					a0 = a4
					a0 += pos
					a1 = a3
					a1 -= pos
					invoke _net_parse_ipv4
					if rv >=s 0 then
						goto .ret
					end

					.next_line:
					pos = line_end
					pos += 1
				end

				.fallback:
				movi @rv, 0x01010101
				.ret:
			end
			ret
		end

	// resolve_ipv4(arg0=host_cstr) -> ret0=net-order IPv4 u32 (0..0xffffffff) or -1
	// Handles dotted-quad IPv4, "localhost", /etc/hosts, or UDP DNS A-record query to /etc/resolv.conf (fallback 1.1.1.1:53).
	align 16
	resolve_ipv4:
		do
			let a1 @ abi.arg1, rv @ abi.ret0
			frame save abi.lr, align 16
				a1 = 2000
				invoke resolve_ipv4_timeout
				if rv <s 0 then
					rv = -1
				end
			end
			ret
		end

	align 16
	resolve_ipv4_timeout:
		do
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
			let a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
			let rv @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
			let host @ abi.s0, hlen @ abi.s1, fd @ abi.s2, txid @ abi.s3, kqfd @ abi.s4
			frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(pkt: u8[512], resp: u8[512], sa: dar.SockAddrIn, kev: dar.Kevent, ts: dar.Timespec, wait_ms: u32, rnd: u16), align 16
				if a1:32 == 0 then
					rv = -110
					goto .ret
				end
				mem32[stack + frame.wait_ms] = a1:32
				host = a0
				if host == 0 then
					rv = -1
					goto .ret
				end
				hlen = 0
				t0:32 = mem8[host + hlen]
				while t0:32 ~= 0 do
					hlen += 1
					t0:32 = mem8[host + hlen]
				end

				// Fast path 1: dotted-quad numeric IPv4
				a0 = host
				a1 = hlen
				invoke _net_parse_ipv4
				if rv >=s 0 then
					goto .ret
				end

				// Fast path 2: "localhost" -> 127.0.0.1 (0x0100007f)
				if hlen == 9 then
					t0:32 = mem32[host + 0]
					movi @t1, 0x61636f6c                // "loca"
					if t0:32 == t1:32 then
						t0:32 = mem32[host + 4]
						movi @t1, 0x736f686c            // "lhos"
						if t0:32 == t1:32 then
							t0:32 = mem8[host + 8]
							if t0:32 == 't' then
								movi @rv, 0x0100007f
								goto .ret
							end
						end
					end
				end

				// Path 3: /etc/hosts lookup
				a0 = host
				a1 = hlen
				invoke _lookup_hosts
				if rv >=s 0 then
					goto .ret
				end

				// Path 4: Live UDP DNS A-record query to /etc/resolv.conf nameserver (fallback 1.1.1.1:53)
				invoke _read_resolv_ns
				kqfd:32 = rv:32                         // temporarily hold ns_ip in kqfd

				// Randomize 16-bit DNS TXID via SYS_GETENTROPY (fallback 0x4b59)
				addr_stack @a0, frame.rnd
				a1 = 2
				if_arch aarch64
					mov x16, dar.SYS_GETENTROPY
					svc 0x80
					b.cc .ge_ok
					neg x0, x0
					.ge_ok:
				elseif_arch x86_64
					mov eax, 0x2000000 | dar.SYS_GETENTROPY
					syscall
					jnc .ge_ok
					neg rax
					.ge_ok:
				end
				if rv == 0 then
					txid:32 = mem16[stack + frame.rnd]
					if txid:32 == 0 then
						movi @txid, 0x4b59
					end
				else
					movi @txid, 0x4b59
				end

				addr_stack @a0, frame.pkt
				a1 = 512
				a2:32 = txid:32
				a3 = host
				invoke _net_dns_query_a
				if rv <s 0 then
					goto .fail
				end
				hlen = rv

				invoke udp_socket
				if rv <s 0 then
					goto .fail
				end
				fd = rv
				a0 = fd
				a1 = 1
				invoke set_nonblock
				if rv <s 0 then
					goto .fail_fd
				end

				// Build Darwin SockAddrIn for ns_ip:53
				addr_stack @t0, frame.sa
				t1 = 0
				mem64[t0 + 0] = t1
				mem64[t0 + 8] = t1
				t1 = dar.SockAddrIn.SIZE
				mem8[t0 + dar.SockAddrIn.sin_len] = t1:32
				t1 = dar.AF_INET
				mem8[t0 + dar.SockAddrIn.sin_family] = t1:32
				movi @t1, 0x3500                        // port 53 BE
				mem16[t0 + dar.SockAddrIn.sin_port] = t1:32
				mem32[t0 + dar.SockAddrIn.sin_addr] = kqfd:32

				a0 = fd
				addr_stack @a1, frame.pkt
				a2 = hlen
				addr_stack @a3, frame.sa
				a4 = 0 // no EINTR retry
				invoke _udp_sendto
				if rv <s 0 then
					goto .fail_fd
				end

				// Wait once for UDP reply via XNU kqueue/kevent
				if_arch aarch64
					mov x16, dar.SYS_KQUEUE
					svc 0x80
					b.cc .kq_ok
					neg x0, x0
					.kq_ok:
				elseif_arch x86_64
					mov eax, 0x2000000 | dar.SYS_KQUEUE
					syscall
					jnc .kq_ok
					neg rax
					.kq_ok:
				end
				if rv <s 0 then
					goto .fail_fd
				end
				kqfd = rv

				// Register EVFILT_READ on fd and wait in a single kevent() call
				mem64[stack + frame.kev + dar.Kevent.ident] = fd
				t0 = dar.EVFILT_READ
				mem16[stack + frame.kev + dar.Kevent.filter] = t0:32
				t0 = dar.EV_ADD | dar.EV_ENABLE
				mem16[stack + frame.kev + dar.Kevent.flags] = t0:32
				t0 = 0
				mem32[stack + frame.kev + dar.Kevent.fflags] = t0:32
				mem64[stack + frame.kev + dar.Kevent.data] = t0
				mem64[stack + frame.kev + dar.Kevent.udata] = t0

				// Split the full unsigned millisecond range into seconds and nanoseconds.
				rv:32 = mem32[stack + frame.wait_ms]
				t1 = 1000
				if_arch x86_64
					xor edx, edx
					div @t1:32
					imul edx, edx, 1000000
				elseif_arch aarch64
					udiv x2, x0, @t1
					msub x3, x2, @t1, x0
					movi @t1, 1000000
					mov x0, x2
					mul x2, x3, @t1
				end
				mem64[stack + frame.ts + dar.Timespec.tv_sec] = rv
				mem64[stack + frame.ts + dar.Timespec.tv_nsec] = a2

				a0 = kqfd
				addr_stack @a1, frame.kev
				a2 = 1
				addr_stack @a3, frame.kev
				a4 = 1
				addr_stack @a5, frame.ts
				if_arch aarch64
					mov x16, dar.SYS_KEVENT
					svc 0x80
					b.cc .kv_ok
					neg x0, x0
					.kv_ok:
				elseif_arch x86_64
					mov r10, @a3
					mov eax, 0x2000000 | dar.SYS_KEVENT
					syscall
					jnc .kv_ok
					neg rax
					.kv_ok:
				end
				hlen = rv

				a0 = kqfd
				invoke close
				if hlen == 0 then
					a0 = fd
					invoke close
					rv = -110
					goto .ret
				end
				if hlen <s 1 then
					goto .fail_fd
				end

				a0 = fd
				addr_stack @a1, frame.resp
				a2 = 512
				a3 = 0
				a4 = 0 // no EINTR retry
				invoke _udp_recvfrom
				hlen = rv
				a0 = fd
				invoke close
				if hlen <s 12 then
					goto .fail
				end

				addr_stack @a0, frame.resp
				a1 = hlen
				a2:32 = txid:32
				invoke _net_dns_resp_a
				goto .ret
				.fail_fd:
				a0 = fd
				invoke close
				.fail:
				rv = -1
				.ret:
			end
			ret
		end

	end

	// 0-byte compatibility stub for legacy callers writing `emit net.dns_text`
	region dns_text, exec
	end

end
