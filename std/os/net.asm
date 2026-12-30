// std/os/net.asm — Layer 2: Unified Cross-OS Zero-Byte Networking Façade
// Targets: `sysv_x64`, `aapcs64`, `darwin_a64`, `darwin_x64`, `win64_x64`, `win64_a64`.
// Dispatches via zero-byte `alias` to:
//   - Linux  (`sysv_x64`, `aapcs64`)       -> std/os/net_linux.asm
//   - macOS  (`darwin_a64`, `darwin_x64`)  -> std/os/net_darwin.asm
//   - Win64  (`win64_x64`, `win64_a64`)    -> std/os/net_win32.asm
// Emits 0 bytes on import. Caller emits `text` (and `iat`/`idt`/`rdata` on win64).
// `emit net.text` is 100% self-contained across all 6 ABIs (zero hidden transitive emits).
//
// Common Cross-OS Aliases (all 6 targets, <= 4 GP args):
//   tcp_listen, tcp_listen_shared, tcp_listen_ex,
//   tcp_listen6, tcp_listen6_shared, tcp_listen6_ex,
//   tcp_accept, tcp_accept_peer, tcp_connect, tcp_connect_nonblock,
//   socket_error, local_port, set_nonblock, set_sockopt, get_sockopt,
//   send_all, recv_some, resolve_ipv4, resolve_ipv4_timeout,
//   udp_socket, udp_bind, udp_connect, udp_sendto, udp_recvfrom,
//   udp_socket6, udp_socket6_dual, udp_bind6, udp_connect6,
//   udp_sendto6, udp_recvfrom6, shutdown, close
//
// resolve_ipv4_timeout(host_cstr, timeout_ms: u32) returns a network-order
// IPv4 address, -110 on timeout (including zero), or -1 on lookup failure.
// One finite network wait; local setup and scheduling may add elapsed time.
// Linux/macOS use nonblocking UDP; an interrupted wait fails without retry.
// Windows uses a private worker which may finish after the caller returns.
// No extra regions required. resolve_ipv4 retains its original defaults.
//
// Listener policy (IPv4 and IPv6):
//   tcp_listen/tcp_listen6       default one owner + fast restart
//                                (Linux/macOS SO_REUSEADDR only; Windows SO_EXCLUSIVEADDRUSE)
//   tcp_listen_shared/..._shared explicit opt-in port sharing
//                                (Linux/macOS SO_REUSEADDR + SO_REUSEPORT; Windows SO_REUSEADDR only)
//   tcp_listen_ex/..._ex(..., mode=TCP_LISTEN_SHARED or 0)
//   A negative result is failure. Bind conflicts normalize to ERR_ADDR_IN_USE
//   (-98), including Winsock's ambiguous WSAEACCES on exclusive binds.
//   Close accepted sockets before restart. Windows can retain exclusivity
//   until outstanding connections finish; callers must handle a busy port.

module_version 1, 0, 0

// Emit text_local for filesystem streams; see net.hydro for ownership and deadlines.
import "net_local.hydro" as ipc
region text_local, align=16
	emit_once ipc.text
end
alias PeerCred = ipc.PeerCred
alias local_listen = ipc.local_listen
alias local_connect = ipc.local_connect
alias local_accept = ipc.local_accept
alias local_close = ipc.local_close
alias local_unlink = ipc.local_unlink
alias local_peer_cred = ipc.local_peer_cred
alias local_timeout_ms = ipc.local_timeout_ms
ERR_UNSUPPORTED = -95
PID_VALID = 1
UID_VALID = 2
GID_VALID = 4
ERR_ADDR_IN_USE     = -98
TCP_LISTEN_EXCLUSIVE = 0
TCP_LISTEN_SHARED    = 1
SO_EXCLUSIVEADDRUSE  = -5

if_abi linux
	import "net_linux.asm" as impl

	SOL_SOCKET   = 1
	SO_REUSEADDR = 2
	SO_REUSEPORT = 15
	SO_ERROR     = 4
	SO_SNDBUF    = 7
	SO_RCVBUF    = 8
	SO_KEEPALIVE = 9
	IPPROTO_TCP  = 6
	TCP_NODELAY  = 1
	IPPROTO_IPV6 = 41
	IPV6_V6ONLY  = 26

	alias tcp_listen           = impl.tcp_listen
	alias tcp_listen_shared    = impl.tcp_listen_shared
	alias tcp_listen_ex        = impl.tcp_listen_ex
	alias tcp_listen6          = impl.tcp_listen6
	alias tcp_listen6_shared   = impl.tcp_listen6_shared
	alias tcp_listen6_ex       = impl.tcp_listen6_ex
	alias tcp_accept           = impl.tcp_accept
	alias tcp_accept_peer      = impl.tcp_accept_peer
	alias tcp_connect          = impl.tcp_connect
	alias tcp_connect_nonblock = impl.tcp_connect_nonblock
	alias socket_error         = impl.socket_error
	alias local_port           = impl.local_port
	alias set_nonblock         = impl.set_nonblock
	alias set_sockopt          = impl.set_sockopt
	alias get_sockopt          = impl.get_sockopt
	alias send_all             = impl.send_all
	alias send_some            = impl.send_some
	alias recv_some            = impl.recv_some
	alias udp_socket           = impl.udp_socket
	alias udp_bind             = impl.udp_bind
	alias udp_connect          = impl.udp_connect
	alias udp_sendto           = impl.udp_sendto
	alias udp_recvfrom         = impl.udp_recvfrom
	alias udp_socket6          = impl.udp_socket6
	alias udp_socket6_dual     = impl.udp_socket6_dual
	alias udp_socket_dual      = impl.udp_socket6_dual
	alias udp_bind6            = impl.udp_bind6
	alias udp_connect6         = impl.udp_connect6
	alias udp_sendto6          = impl.udp_sendto6
	alias udp_recvfrom6        = impl.udp_recvfrom6
	alias shutdown             = impl.shutdown
	alias close                = impl.close
	alias resolve_ipv4         = impl.resolve_ipv4
	alias resolve_ipv4_timeout = impl.resolve_ipv4_timeout

	region text, align=16
		emit impl.text
	end
elseif_abi darwin
	import "net_darwin.asm" as impl

	SOL_SOCKET   = 0xffff
	SO_REUSEADDR = 0x0004
	SO_REUSEPORT = 0x0200
	SO_KEEPALIVE = 0x0008
	SO_SNDBUF    = 0x1001
	SO_RCVBUF    = 0x1002
	SO_ERROR     = 0x1007
	SO_NOSIGPIPE = 0x1022
	IPPROTO_TCP  = 6
	TCP_NODELAY  = 1
	IPPROTO_IPV6 = 41
	IPV6_V6ONLY  = 27

	alias tcp_listen           = impl.tcp_listen
	alias tcp_listen_shared    = impl.tcp_listen_shared
	alias tcp_listen_ex        = impl.tcp_listen_ex
	alias tcp_listen6          = impl.tcp_listen6
	alias tcp_listen6_shared   = impl.tcp_listen6_shared
	alias tcp_listen6_ex       = impl.tcp_listen6_ex
	alias tcp_accept           = impl.tcp_accept
	alias tcp_accept_peer      = impl.tcp_accept_peer
	alias tcp_connect          = impl.tcp_connect
	alias tcp_connect_nonblock = impl.tcp_connect_nonblock
	alias socket_error         = impl.socket_error
	alias local_port           = impl.local_port
	alias set_nonblock         = impl.set_nonblock
	alias set_sockopt          = impl.set_sockopt
	alias get_sockopt          = impl.get_sockopt
	alias send_all             = impl.send_all
	alias send_some            = impl.send_some
	alias recv_some            = impl.recv_some
	alias udp_socket           = impl.udp_socket
	alias udp_bind             = impl.udp_bind
	alias udp_connect          = impl.udp_connect
	alias udp_sendto           = impl.udp_sendto
	alias udp_recvfrom         = impl.udp_recvfrom
	alias udp_socket6          = impl.udp_socket6
	alias udp_socket6_dual     = impl.udp_socket6_dual
	alias udp_socket_dual      = impl.udp_socket6_dual
	alias udp_bind6            = impl.udp_bind6
	alias udp_connect6         = impl.udp_connect6
	alias udp_sendto6          = impl.udp_sendto6
	alias udp_recvfrom6        = impl.udp_recvfrom6
	alias shutdown             = impl.shutdown
	alias close                = impl.close
	alias resolve_ipv4         = impl.resolve_ipv4
	alias resolve_ipv4_timeout = impl.resolve_ipv4_timeout

	region text, align=16
		emit impl.text
	end

	// 0-byte compatibility stub for legacy callers writing `emit net.dns_text`
	region dns_text
		emit impl.dns_text
	end
elseif_abi win64
	import "net_win32.asm" as impl

	SOL_SOCKET   = 0xffff
	SO_REUSEADDR = 0x0004
	SO_KEEPALIVE = 0x0008
	SO_SNDBUF    = 0x1001
	SO_RCVBUF    = 0x1002
	SO_ERROR     = 0x1007
	IPPROTO_TCP  = 6
	TCP_NODELAY  = 1
	IPPROTO_IPV6 = 41
	IPV6_V6ONLY  = 27

	alias tcp_listen           = impl.tcp_listen
	alias tcp_listen_shared    = impl.tcp_listen_shared
	alias tcp_listen_ex        = impl.tcp_listen_ex
	alias tcp_listen6          = impl.tcp_listen6
	alias tcp_listen6_shared   = impl.tcp_listen6_shared
	alias tcp_listen6_ex       = impl.tcp_listen6_ex
	alias tcp_accept           = impl.tcp_accept
	alias tcp_accept_peer      = impl.tcp_accept_peer
	alias tcp_connect          = impl.tcp_connect
	alias tcp_connect_nonblock = impl.tcp_connect_nonblock
	alias socket_error         = impl.socket_error
	alias local_port           = impl.local_port
	alias set_nonblock         = impl.set_nonblock
	alias set_sockopt          = impl.set_sockopt
	alias get_sockopt          = impl.get_sockopt
	alias send_all             = impl.send_all
	alias send_some            = impl.send_some
	alias recv_some            = impl.recv_some
	alias resolve_ipv4         = impl.resolve_ipv4
	alias resolve_ipv4_timeout = impl.resolve_ipv4_timeout
	alias init                 = impl.init
	alias cleanup              = impl.cleanup
	alias close                = impl.close
	alias shutdown             = impl.shutdown
	alias poll                 = impl.poll
	alias last_error           = impl.last_error
	alias udp_socket           = impl.udp_socket
	alias udp_bind             = impl.udp_bind
	alias udp_connect          = impl.udp_connect
	alias udp_sendto           = impl.udp_sendto
	alias udp_recvfrom         = impl.udp_recvfrom
	alias udp_socket6          = impl.udp_socket6
	alias udp_socket6_dual     = impl.udp_socket6_dual
	alias udp_socket_dual      = impl.udp_socket6_dual
	alias udp_bind6            = impl.udp_bind6
	alias udp_connect6         = impl.udp_connect6
	alias udp_sendto6          = impl.udp_sendto6
	alias udp_recvfrom6        = impl.udp_recvfrom6

	region text, align=16
		emit impl.text
	end

	region iat, align=8
		emit impl.iat
	end

	region idt, align=4
		emit impl.idt
	end

	region rdata, align=8
		emit impl.rdata
	end
end
