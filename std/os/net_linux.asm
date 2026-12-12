// std/os/net_linux.asm — Layer 2: Dual-Arch Linux TCP/UDP Networking & DNS Resolver
// Dependencies: Layer 0 (std/abi/linux.asm), Layer 1 (std/net/http.asm, std/net/dns.asm), Layer 2 (std/os/linux.asm)
// Emits 0 bytes on import. 100% pure portable `do ... end` (`sysv_x64`, `aapcs64`).
// Regions: text
//
// Provides clean zero-dependency socket helpers:
//   tcp_listen(ipv4_net_u32, port_host_u16, backlog) -> listen_fd or -errno
//   tcp_accept(listen_fd, nonblock_flag)             -> client_fd or -errno
//   tcp_connect(ipv4_net_u32, port_host_u16)         -> sock_fd or -errno
//   send_all(fd, buf, len)                           -> bytes sent or -errno
//   recv_some(fd, buf, len)                          -> bytes read, 0=EOF, or -errno
//   resolve_ipv4(host_cstr)                          -> net-order IPv4 u32 or -1
//     (handles "localhost", dotted-quad IPv4 directly, or live UDP DNS A-record query to 1.1.1.1:53)

module_version 1, 0, 0

import "../abi/linux.asm" as sys
import "../net/http.asm" as http
import "../net/dns.asm" as dns
import "linux.asm" as linux

// ============================================================================
// Unified Contracts (`sysv_x64`, `aapcs64`)
// ============================================================================

contract tcp_listen
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 112
	stack_net 0
end

contract tcp_accept
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 64
	stack_net 0
end

contract tcp_connect
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 96
	stack_net 0
end

contract send_all
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 48
	stack_net 0
end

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

// hydro: function udp_sendto(sock: i32, buf: *const u8, len: usize, dst_addr: *const u8): isize
contract udp_sendto
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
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

contract resolve_ipv4
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 1280
	stack_net 0
end

// ============================================================================
// Implementation Region
// ============================================================================

region text, align=16

// tcp_listen(arg0=ipv4_net_u32, arg1=port_host_u16, arg2=backlog) -> ret0=fd or -errno
align 16
tcp_listen:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4
		let rv @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let ip @ abi.s0, port @ abi.s1, backlog @ abi.s2, fd @ abi.s3
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, locals(sa: sys.SockAddrIn, one: u32), align 16
			ip:32 = a0:32
			port:32 = a1:32
			backlog:32 = a2:32

			a0 = sys.AF_INET
			movi @a1, sys.SOCK_STREAM | sys.SOCK_CLOEXEC
			a2 = 0
			invoke linux.socket
			if rv <s 0 then
				goto .ret
			end
			fd = rv

			// SO_REUSEADDR = 1
			t0 = 1
			mem32[stack + frame.one] = t0:32
			a0 = fd
			a1 = sys.SOL_SOCKET
			a2 = sys.SO_REUSEADDR
			addr_stack @a3, frame.one
			a4 = 4
			invoke linux.setsockopt

			// Build SockAddrIn (port big-endian)
			t0 = 0
			mem64[stack + frame.sa + 0] = t0
			mem64[stack + frame.sa + 8] = t0
			t0 = sys.AF_INET
			mem16[stack + frame.sa + sys.SockAddrIn.sin_family] = t0:32
			t0 = port
			t0 &= 0xFF
			t0 <<= 8
			t1 = port
			t1 >>= 8
			t1 &= 0xFF
			t0 |= t1
			mem16[stack + frame.sa + sys.SockAddrIn.sin_port] = t0:32
			mem32[stack + frame.sa + sys.SockAddrIn.sin_addr] = ip:32

			a0 = fd
			addr_stack @a1, frame.sa
			a2 = sys.SockAddrIn.SIZE
			invoke linux.bind
			if rv <s 0 then
				goto .fail_close
			end

			a0 = fd
			a1:32 = backlog:32
			invoke linux.listen
			if rv <s 0 then
				goto .fail_close
			end

			rv = fd
			goto .ret
			.fail_close:
			ip = rv
			a0 = fd
			invoke linux.close
			rv = ip
			.ret:
		end
		ret
	end

// tcp_accept(arg0=listen_fd, arg1=nonblock_bool) -> ret0=client_fd or -errno (sets TCP_NODELAY)
align 16
tcp_accept:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4
		let rv @ abi.ret0, t0 @ abi.t0
		let fd @ abi.s0, aflags @ abi.s1
		frame save abi.lr, abi.s0, abi.s1, locals(one: u32), align 16
			fd = a0
			movi @aflags, sys.SOCK_CLOEXEC
			if a1:32 ~= 0 then
				movi @t0, sys.SOCK_NONBLOCK
				aflags |= t0
			end
			repeat
				a0 = fd
				a1 = 0
				a2 = 0
				a3 = aflags
				invoke linux.accept4
				t0 = -sys.EINTR
			until rv ~= t0
			if rv <s 0 then
				goto .ret
			end
			fd = rv
			t0 = 1
			mem32[stack + frame.one] = t0:32
			a0 = fd
			a1 = sys.IPPROTO_TCP
			a2 = sys.TCP_NODELAY
			addr_stack @a3, frame.one
			a4 = 4
			invoke linux.setsockopt
			rv = fd
			.ret:
		end
		ret
	end

// tcp_connect(arg0=ipv4_net_u32, arg1=port_host_u16) -> ret0=fd or -errno (sets TCP_NODELAY)
align 16
tcp_connect:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4
		let rv @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let ip @ abi.s0, port @ abi.s1, fd @ abi.s2
		frame save abi.lr, abi.s0, abi.s1, abi.s2, locals(sa: sys.SockAddrIn, one: u32), align 16
			ip:32 = a0:32
			port:32 = a1:32

			a0 = sys.AF_INET
			movi @a1, sys.SOCK_STREAM | sys.SOCK_CLOEXEC
			a2 = 0
			invoke linux.socket
			if rv <s 0 then
				goto .ret
			end
			fd = rv

			t0 = 0
			mem64[stack + frame.sa + 0] = t0
			mem64[stack + frame.sa + 8] = t0
			t0 = sys.AF_INET
			mem16[stack + frame.sa + sys.SockAddrIn.sin_family] = t0:32
			t0 = port
			t0 &= 0xFF
			t0 <<= 8
			t1 = port
			t1 >>= 8
			t1 &= 0xFF
			t0 |= t1
			mem16[stack + frame.sa + sys.SockAddrIn.sin_port] = t0:32
			mem32[stack + frame.sa + sys.SockAddrIn.sin_addr] = ip:32

			repeat
				a0 = fd
				addr_stack @a1, frame.sa
				a2 = sys.SockAddrIn.SIZE
				invoke linux.connect
				t0 = -sys.EINTR
			until rv ~= t0
			if rv <s 0 then
				goto .fail_close
			end

			t0 = 1
			mem32[stack + frame.one] = t0:32
			a0 = fd
			a1 = sys.IPPROTO_TCP
			a2 = sys.TCP_NODELAY
			addr_stack @a3, frame.one
			a4 = 4
			invoke linux.setsockopt
			rv = fd
			goto .ret
			.fail_close:
			ip = rv
			a0 = fd
			invoke linux.close
			rv = ip
			.ret:
		end
		ret
	end

// send_all(arg0=fd, arg1=buf, arg2=len) -> ret0=total_sent or -errno (uses MSG_NOSIGNAL)
align 16
send_all:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
		let rv @ abi.ret0, t0 @ abi.t0
		let fd @ abi.s0, cur @ abi.s1, rem @ abi.s2, total @ abi.s3
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, align 16
			fd = a0
			cur = a1
			rem = a2
			total = a2
			while rem ~= 0 do
				a0 = fd
				a1 = cur
				a2 = rem
				movi @a3, sys.MSG_NOSIGNAL
				a4 = 0
				a5 = 0
				invoke linux.sendto
				if rv >s 0 then
					cur += rv
					rem -= rv
				else
					if rv == 0 then
						rv = -sys.EIO
						goto .ret
					end
					t0 = -sys.EINTR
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

// recv_some(arg0=fd, arg1=buf, arg2=len) -> ret0=bytes_read, 0=EOF, or -errno
align 16
recv_some:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
		let rv @ abi.ret0, t0 @ abi.t0
		let fd @ abi.s0, buf @ abi.s1, len @ abi.s2
		frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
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
				invoke linux.recvfrom
				t0 = -sys.EINTR
			until rv ~= t0
		end
		ret
	end

// udp_socket() -> ret0=fd or -errno
align 16
udp_socket:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		frame save abi.lr, align 16
			a0 = sys.AF_INET
			movi @a1, sys.SOCK_DGRAM | sys.SOCK_CLOEXEC
			a2 = 0
			invoke linux.socket
		end
		ret
	end

// udp_bind(arg0=sock, arg1=ipv4_net_u32, arg2=port_host_u16) -> ret0=0 or -errno
align 16
udp_bind:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let t0 @ abi.t0, t1 @ abi.t1
		frame save abi.lr, locals(sa: sys.SockAddrIn), align 16
			t0 = 0
			mem64[stack + frame.sa + 0] = t0
			mem64[stack + frame.sa + 8] = t0
			t0 = sys.AF_INET
			mem16[stack + frame.sa + sys.SockAddrIn.sin_family] = t0:32
			t0 = a2
			t0 &= 0xFF
			t0 <<= 8
			t1 = a2
			t1 >>= 8
			t1 &= 0xFF
			t0 |= t1
			mem16[stack + frame.sa + sys.SockAddrIn.sin_port] = t0:32
			mem32[stack + frame.sa + sys.SockAddrIn.sin_addr] = a1:32
			addr_stack @a1, frame.sa
			a2 = sys.SockAddrIn.SIZE
			invoke linux.bind
		end
		ret
	end

// udp_sendto(arg0=sock, arg1=buf, arg2=len, arg3=SockAddrIn*) -> ret0=bytes_sent or -errno
align 16
udp_sendto:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
		let rv @ abi.ret0, t0 @ abi.t0
		let fd @ abi.s0, buf @ abi.s1, len @ abi.s2, dst @ abi.s3
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, align 16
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
				a5 = sys.SockAddrIn.SIZE
				invoke linux.sendto
				t0 = -sys.EINTR
			until rv ~= t0
		end
		ret
	end

// udp_recvfrom(arg0=sock, arg1=buf, arg2=len, arg3=SockAddrIn*_or_0) -> ret0=bytes_read or -errno
align 16
udp_recvfrom:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
		let rv @ abi.ret0, t0 @ abi.t0
		let fd @ abi.s0, buf @ abi.s1, len @ abi.s2, src @ abi.s3
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, locals(slen: u32), align 16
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
					t0 = sys.SockAddrIn.SIZE
					mem32[stack + frame.slen] = t0:32
					addr_stack @a5, frame.slen
				else
					a5 = 0
				end
				invoke linux.recvfrom
				t0 = -sys.EINTR
			until rv ~= t0
		end
		ret
	end

// shutdown(arg0=sock, arg1=how) -> ret0=0 or -errno
align 16
shutdown:
	do
		frame save abi.lr, align 16
			invoke linux.shutdown
		end
		ret
	end

// close(arg0=sock) -> ret0=0 or -errno
align 16
close:
	do
		frame save abi.lr, align 16
			invoke linux.close
		end
		ret
	end

// resolve_ipv4(arg0=host_cstr) -> ret0=net-order u32 IPv4 or -1
align 16
resolve_ipv4:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
		let rv @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let host @ abi.s0, qlen @ abi.s1, fd @ abi.s2
		frame save abi.lr, abi.s0, abi.s1, abi.s2, locals(pkt: u8[512], resp: u8[512], sa: sys.SockAddrIn, pfd: sys.PollFd), align 16
			host = a0
			// Compute length
			a1 = 0
			t0:32 = mem8[host + a1]
			while t0:32 ~= 0 do
				a1 += 1
				t0:32 = mem8[host + a1]
			end

			// Fast path 1: "localhost" -> 127.0.0.1 (0x0100007f)
			if a1 == 9 then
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

			// Fast path 2: dotted-quad IPv4
			a0 = host
			invoke http.parse_ipv4
			if rv >=s 0 then
				goto .ret
			end

			// Path 3: Live RFC 1035 UDP DNS A-record query to 1.1.1.1:53 (timeout 2000 ms)
			addr_stack @a0, frame.pkt
			a1 = 512
			movi @a2, 0x4b59                        // TXID "KY"
			a3 = host
			invoke dns.build_query_a
			if rv <s 0 then
				goto .fail
			end
			qlen = rv

			a0 = sys.AF_INET
			movi @a1, sys.SOCK_DGRAM | sys.SOCK_CLOEXEC
			a2 = 0
			invoke linux.socket
			if rv <s 0 then
				goto .fail
			end
			fd = rv

			addr_stack @t0, frame.sa
			t1 = 0
			mem64[t0 + 0] = t1
			mem64[t0 + 8] = t1
			t1 = sys.AF_INET
			mem16[t0 + sys.SockAddrIn.sin_family] = t1:32
			movi @t1, 0x3500                        // port 53 BE
			mem16[t0 + sys.SockAddrIn.sin_port] = t1:32
			movi @t1, 0x01010101                    // 1.1.1.1
			mem32[t0 + sys.SockAddrIn.sin_addr] = t1:32

			a0 = fd
			addr_stack @a1, frame.pkt
			a2 = qlen
			a3 = 0
			addr_stack @a4, frame.sa
			a5 = sys.SockAddrIn.SIZE
			invoke linux.sendto
			if rv <s 0 then
				goto .fail_close
			end

			// Poll up to 2000 ms for UDP reply
			addr_stack @t0, frame.pfd
			mem32[t0 + sys.PollFd.fd] = fd:32
			t1 = sys.POLLIN
			mem16[t0 + sys.PollFd.events] = t1:32
			t1 = 0
			mem16[t0 + sys.PollFd.revents] = t1:32
			a0 = t0
			a1 = 1
			a2 = 2000
			invoke linux.poll
			if rv ~= 1 then
				goto .fail_close
			end

			a0 = fd
			addr_stack @a1, frame.resp
			a2 = 512
			a3 = 0
			a4 = 0
			a5 = 0
			invoke linux.recvfrom
			qlen = rv
			a0 = fd
			invoke linux.close
			if qlen <s 12 then
				goto .fail
			end

			addr_stack @a0, frame.resp
			a1 = qlen
			movi @a2, 0x4b59
			invoke dns.parse_response_a
			goto .ret
			.fail_close:
			a0 = fd
			invoke linux.close
			.fail:
			rv = -1
			.ret:
		end
		ret
	end

end
