// std/i386/net.asm — 32-bit x86 TCP listener library (sysv_x86 PIC ELF + win32_x86 COFF)
//
// Emits 0 bytes on import. Callers (or `sapphire export`) emit `text`.
// Exports cdecl C procedures with 32-bit pointers and 32-bit results:
//   init()                                                        -> 0 or error
//   cleanup()                                                     -> 0 or error
//   tcp_listen(ipv4_net_u32, port_host_u16, backlog)               -> fd or negative error
//   tcp_listen_shared(ipv4_net_u32, port_host_u16, backlog)        -> fd or negative error
//   tcp_listen_ex(ipv4_net_u32, port_host_u16, backlog, mode)      -> fd or negative error
//   tcp_listen6(addr_16bytes_ptr_or_0, port_host_u16, backlog)     -> fd or negative error
//   tcp_listen6_shared(addr_16bytes_ptr_or_0, port_host_u16, backlog) -> fd or negative error
//   tcp_listen6_ex(addr_16bytes_ptr_or_0, port_host_u16, backlog, mode) -> fd or negative error
//   local_port(fd)                                                -> host-order u16 port or negative error
//   close(sock)                                                   -> 0 or negative error
//
// Listener policy matches std/os/net.asm:
//   mode is a flags mask; only bit 0 (TCP_LISTEN_SHARED) is defined, matching
//   the 64-bit listeners (mode & 1). Reserved bits are ignored.
//   mode bit 0 clear / default: exclusive owner with fast restart
//     Linux  : SO_REUSEADDR only; bind conflicts return -98 (EADDRINUSE).
//     Windows: SO_EXCLUSIVEADDRUSE; bind conflicts normalize WSAEADDRINUSE and
//              WSAEACCES to -98.
//   mode bit 0 set / *_shared: explicit opt-in port sharing
//     Linux  : SO_REUSEADDR + SO_REUSEPORT.
//     Windows: SO_REUSEADDR only.
//   IPv6 accepts a 16-byte address pointer; zero selects in6addr_any.
//   Failed binds/listens close the socket before returning.
//
// sysv_x86 uses direct Linux i386 syscalls (no libc calls, no relocations, PIC
// safe). win32_x86 uses stdcall ws2_32.dll imports through dll_import.

module_version 1, 0, 0

ERR_ADDR_IN_USE      = -98
TCP_LISTEN_EXCLUSIVE = 0
TCP_LISTEN_SHARED    = 1
SO_EXCLUSIVEADDRUSE  = -5

_SA_IN_SIZE  = 16
_SA_IN_PORT  = 2
_SA_IN_ADDR  = 4
_SA_IN6_SIZE = 28
_SA_IN6_PORT = 2
_SA_IN6_ADDR = 8

if_abi win32_x86
	dll_import ws2, "WS2_32.dll"
		WSAStartup, stdcall 8
		WSACleanup, stdcall 0
		WSAGetLastError, stdcall 0
		socket, stdcall 12
		closesocket, stdcall 4
		setsockopt, stdcall 20
		bind, stdcall 12
		listen, stdcall 8
		getsockname, stdcall 12
	end

	_WSA_VERSION    = 0x0202
	_AF_INET        = 2
	_AF_INET6       = 23
	_SOCK_STREAM    = 1
	_IPPROTO_TCP    = 6
	_SOL_SOCKET     = 0xFFFF
	_SO_REUSEADDR   = 0x0004
	_WSAEADDRINUSE  = 10048
	_WSAEACCES      = 10013
	_WSADATA_BYTES  = 400

	// hydro: function init(): i32
	contract init
		stack_args 0
		outputs eax
		clobbers abi.volatile_gp, flags
		stack_max 448
		stack_net 0
	end

	// hydro: function cleanup(): i32
	contract cleanup
		stack_args 0
		outputs eax
		clobbers abi.volatile_gp, flags
		stack_max 16
		stack_net 0
	end

	// hydro: function tcp_listen(ipv4_net: u32, port_host: u16, backlog: i32): i32
	contract tcp_listen
		stack_args 12
		outputs eax
		clobbers abi.volatile_gp, flags
		stack_max 96
		stack_net 0
	end

	// hydro: function tcp_listen_shared(ipv4_net: u32, port_host: u16, backlog: i32): i32
	contract tcp_listen_shared
		stack_args 12
		outputs eax
		clobbers abi.volatile_gp, flags
		stack_max 96
		stack_net 0
	end

	// hydro: function tcp_listen_ex(ipv4_net: u32, port_host: u16, backlog: i32, mode: u32): i32
	contract tcp_listen_ex
		stack_args 16
		outputs eax
		clobbers abi.volatile_gp, flags
		stack_max 96
		stack_net 0
	end

	// hydro: function tcp_listen6(addr: *const u8, port_host: u16, backlog: i32): i32
	contract tcp_listen6
		stack_args 12
		outputs eax
		clobbers abi.volatile_gp, flags
		stack_max 128
		stack_net 0
	end

	// hydro: function tcp_listen6_shared(addr: *const u8, port_host: u16, backlog: i32): i32
	contract tcp_listen6_shared
		stack_args 12
		outputs eax
		clobbers abi.volatile_gp, flags
		stack_max 128
		stack_net 0
	end

	// hydro: function tcp_listen6_ex(addr: *const u8, port_host: u16, backlog: i32, mode: u32): i32
	contract tcp_listen6_ex
		stack_args 16
		outputs eax
		clobbers abi.volatile_gp, flags
		stack_max 128
		stack_net 0
	end

	// hydro: function local_port(fd: i32): i32
	contract local_port
		stack_args 4
		outputs eax
		clobbers abi.volatile_gp, flags
		stack_max 64
		stack_net 0
	end

	// hydro: function close(sock: i32): i32
	contract close
		stack_args 4
		outputs eax
		clobbers abi.volatile_gp, flags
		stack_max 16
		stack_net 0
	end

	region text, align=16

	// init(): WSAStartup(2.2, &wsa)
	align 16
	init:
		sub esp, _WSADATA_BYTES
		mov eax, esp
		push eax
		push _WSA_VERSION
		call [iat_WSAStartup]
		add esp, _WSADATA_BYTES
		ret

		align 16
	cleanup:
		call [iat_WSACleanup]
		ret

		// tcp_listen(ip, port, backlog): exclusive mode
		align 16
	tcp_listen:
		xor eax, eax
		jmp _win_v4_common

		align 16
	tcp_listen_shared:
		mov eax, TCP_LISTEN_SHARED
		jmp _win_v4_common

		align 16
	tcp_listen_ex:
		mov eax, dword [esp + 16]
		// Fall through into the shared IPv4 listener body with mode in eax.
	_win_v4_common:
		push ebx
		push esi
		push edi
		sub esp, 32
		// Stack locals: sa[0..15], opt[16], mode[20], fd[24], result[28].
		mov dword [esp + 20], eax
		xor eax, eax
		mov dword [esp + 0], eax
		mov dword [esp + 4], eax
		mov dword [esp + 8], eax
		mov dword [esp + 12], eax
		mov word [esp + 0], _AF_INET
		movzx eax, word [esp + 52]
		bswap eax
		shr eax, 16
		mov word [esp + 2], ax
		mov eax, dword [esp + 48]
		mov dword [esp + 4], eax

		push _IPPROTO_TCP
		push _SOCK_STREAM
		push _AF_INET
		call [iat_socket]
		cmp eax, -1
		je .ws_ret_neg1
		mov ebx, eax
		mov dword [esp + 16], 1

		mov eax, dword [esp + 20]
		test eax, 1
		jnz .ws_shared
		lea eax, [esp + 16]
		push 4
		push eax
		push SO_EXCLUSIVEADDRUSE
		push _SOL_SOCKET
		push ebx
		call [iat_setsockopt]
		test eax, eax
		jnz .ws_fail_close
		jmp .ws_opts_ok
	.ws_shared:
		lea eax, [esp + 16]
		push 4
		push eax
		push _SO_REUSEADDR
		push _SOL_SOCKET
		push ebx
		call [iat_setsockopt]
		test eax, eax
		jnz .ws_fail_close
	.ws_opts_ok:
		lea eax, [esp + 0]
		push _SA_IN_SIZE
		push eax
		push ebx
		call [iat_bind]
		test eax, eax
		jnz .ws_bind_fail
		push dword [esp + 56]
		push ebx
		call [iat_listen]
		test eax, eax
		jnz .ws_bind_fail
		mov eax, ebx
		jmp .ws_ret
	.ws_bind_fail:
		call [iat_WSAGetLastError]
		cmp eax, _WSAEADDRINUSE
		je .ws_in_use
		cmp eax, _WSAEACCES
		je .ws_in_use
		mov dword [esp + 28], -1
		jmp .ws_close_ret
	.ws_in_use:
		mov dword [esp + 28], ERR_ADDR_IN_USE
		jmp .ws_close_ret
	.ws_fail_close:
		mov dword [esp + 28], -1
	.ws_close_ret:
		push ebx
		call [iat_closesocket]
		mov eax, dword [esp + 28]
		jmp .ws_ret
	.ws_ret_neg1:
		mov eax, -1
	.ws_ret:
		add esp, 32
		pop edi
		pop esi
		pop ebx
		ret

		// tcp_listen6(addr, port, backlog): exclusive mode
		align 16
	tcp_listen6:
		xor eax, eax
		jmp _win_v6_common

		align 16
	tcp_listen6_shared:
		mov eax, TCP_LISTEN_SHARED
		jmp _win_v6_common

		align 16
	tcp_listen6_ex:
		mov eax, dword [esp + 16]
		// Fall through into the shared IPv6 listener body with mode in eax.
	_win_v6_common:
		push ebx
		push esi
		push edi
		sub esp, 48
		// Stack locals: sa[0..27], opt[28], mode[32], fd[36], result[40].
		mov dword [esp + 32], eax
		xor eax, eax
		mov dword [esp + 0], eax
		mov dword [esp + 4], eax
		mov dword [esp + 8], eax
		mov dword [esp + 12], eax
		mov dword [esp + 16], eax
		mov dword [esp + 20], eax
		mov dword [esp + 24], eax
		mov word [esp + 0], _AF_INET6
		movzx eax, word [esp + 68]
		bswap eax
		shr eax, 16
		mov word [esp + 2], ax
		mov edx, dword [esp + 64]
		test edx, edx
		jz .ws6_no_addr
		mov eax, dword [edx + 0]
		mov dword [esp + 8], eax
		mov eax, dword [edx + 4]
		mov dword [esp + 12], eax
		mov eax, dword [edx + 8]
		mov dword [esp + 16], eax
		mov eax, dword [edx + 12]
		mov dword [esp + 20], eax
	.ws6_no_addr:
		push _IPPROTO_TCP
		push _SOCK_STREAM
		push _AF_INET6
		call [iat_socket]
		cmp eax, -1
		je .ws6_ret_neg1
		mov ebx, eax
		mov dword [esp + 28], 1

		mov eax, dword [esp + 32]
		test eax, 1
		jnz .ws6_shared
		lea eax, [esp + 28]
		push 4
		push eax
		push SO_EXCLUSIVEADDRUSE
		push _SOL_SOCKET
		push ebx
		call [iat_setsockopt]
		test eax, eax
		jnz .ws6_fail_close
		jmp .ws6_opts_ok
	.ws6_shared:
		lea eax, [esp + 28]
		push 4
		push eax
		push _SO_REUSEADDR
		push _SOL_SOCKET
		push ebx
		call [iat_setsockopt]
		test eax, eax
		jnz .ws6_fail_close
	.ws6_opts_ok:
		lea eax, [esp + 0]
		push _SA_IN6_SIZE
		push eax
		push ebx
		call [iat_bind]
		test eax, eax
		jnz .ws6_bind_fail
		push dword [esp + 72]
		push ebx
		call [iat_listen]
		test eax, eax
		jnz .ws6_bind_fail
		mov eax, ebx
		jmp .ws6_ret
	.ws6_bind_fail:
		call [iat_WSAGetLastError]
		cmp eax, _WSAEADDRINUSE
		je .ws6_in_use
		cmp eax, _WSAEACCES
		je .ws6_in_use
		mov dword [esp + 40], -1
		jmp .ws6_close_ret
	.ws6_in_use:
		mov dword [esp + 40], ERR_ADDR_IN_USE
		jmp .ws6_close_ret
	.ws6_fail_close:
		mov dword [esp + 40], -1
	.ws6_close_ret:
		push ebx
		call [iat_closesocket]
		mov eax, dword [esp + 40]
		jmp .ws6_ret
	.ws6_ret_neg1:
		mov eax, -1
	.ws6_ret:
		add esp, 48
		pop edi
		pop esi
		pop ebx
		ret

		// local_port(fd) -> host-order u16 port or -1
		align 16
	local_port:
		sub esp, 36
		// Stack locals: sa[0..27], slen[28].
		mov dword [esp + 28], _SA_IN6_SIZE
		mov edx, dword [esp + 40]
		lea eax, [esp + 28]
		lea ecx, [esp + 0]
		push eax
		push ecx
		push edx
		call [iat_getsockname]
		test eax, eax
		jnz .wp_fail
		movzx eax, word [esp + 2]
		bswap eax
		shr eax, 16
		jmp .wp_ret
	.wp_fail:
		mov eax, -1
	.wp_ret:
		add esp, 36
		ret

		// close(sock): closesocket
		align 16
	close:
		mov eax, dword [esp + 4]
		push eax
		call [iat_closesocket]
		ret

	end

elseif_abi sysv_x86

	_LINUX_SYS_CLOSE       = 6
	_LINUX_SYS_SOCKET      = 359
	_LINUX_SYS_BIND        = 361
	_LINUX_SYS_LISTEN      = 363
	_LINUX_SYS_SETSOCKOPT  = 366
	_LINUX_SYS_GETSOCKNAME = 367
	_LINUX_SOCK_STREAM     = 1
	_LINUX_SOCK_CLOEXEC    = 0x80000
	_LINUX_AF_INET         = 2
	_LINUX_AF_INET6        = 10
	_LINUX_SOL_SOCKET      = 1
	_LINUX_SO_REUSEADDR    = 2
	_LINUX_SO_REUSEPORT    = 15

	// hydro: function init(): i32
	contract init
		stack_args 0
		outputs eax
		clobbers abi.volatile_gp, flags
		stack_max 0
		stack_net 0
	end

	// hydro: function cleanup(): i32
	contract cleanup
		stack_args 0
		outputs eax
		clobbers abi.volatile_gp, flags
		stack_max 0
		stack_net 0
	end

	// hydro: function tcp_listen(ipv4_net: u32, port_host: u16, backlog: i32): i32
	contract tcp_listen
		stack_args 12
		outputs eax
		clobbers abi.volatile_gp, flags
		stack_max 48
		stack_net 0
	end

	// hydro: function tcp_listen_shared(ipv4_net: u32, port_host: u16, backlog: i32): i32
	contract tcp_listen_shared
		stack_args 12
		outputs eax
		clobbers abi.volatile_gp, flags
		stack_max 48
		stack_net 0
	end

	// hydro: function tcp_listen_ex(ipv4_net: u32, port_host: u16, backlog: i32, mode: u32): i32
	contract tcp_listen_ex
		stack_args 16
		outputs eax
		clobbers abi.volatile_gp, flags
		stack_max 48
		stack_net 0
	end

	// hydro: function tcp_listen6(addr: *const u8, port_host: u16, backlog: i32): i32
	contract tcp_listen6
		stack_args 12
		outputs eax
		clobbers abi.volatile_gp, flags
		stack_max 64
		stack_net 0
	end

	// hydro: function tcp_listen6_shared(addr: *const u8, port_host: u16, backlog: i32): i32
	contract tcp_listen6_shared
		stack_args 12
		outputs eax
		clobbers abi.volatile_gp, flags
		stack_max 64
		stack_net 0
	end

	// hydro: function tcp_listen6_ex(addr: *const u8, port_host: u16, backlog: i32, mode: u32): i32
	contract tcp_listen6_ex
		stack_args 16
		outputs eax
		clobbers abi.volatile_gp, flags
		stack_max 64
		stack_net 0
	end

	// hydro: function local_port(fd: i32): i32
	contract local_port
		stack_args 4
		outputs eax
		clobbers abi.volatile_gp, flags
		stack_max 40
		stack_net 0
	end

	// hydro: function close(sock: i32): i32
	contract close
		stack_args 4
		outputs eax
		clobbers abi.volatile_gp, flags
		stack_max 4
		stack_net 0
	end

	region text, align=16

	align 16
	init:
		xor eax, eax
		ret

		align 16
	cleanup:
		xor eax, eax
		ret

		// tcp_listen(ip, port, backlog): exclusive mode
		align 16
	tcp_listen:
		xor eax, eax
		jmp _linux_v4_common

		align 16
	tcp_listen_shared:
		mov eax, TCP_LISTEN_SHARED
		jmp _linux_v4_common

		align 16
	tcp_listen_ex:
		mov eax, dword [esp + 16]
		// Fall through into the shared IPv4 listener body with mode in eax.
	_linux_v4_common:
		push ebx
		push esi
		push edi
		sub esp, 32
		// Stack locals: sa[0..15], opt[16], mode[20], fd[24], err[28].
		mov dword [esp + 20], eax
		xor eax, eax
		mov dword [esp + 0], eax
		mov dword [esp + 4], eax
		mov dword [esp + 8], eax
		mov dword [esp + 12], eax
		mov word [esp + 0], _LINUX_AF_INET
		movzx eax, word [esp + 52]
		bswap eax
		shr eax, 16
		mov word [esp + 2], ax
		mov eax, dword [esp + 48]
		mov dword [esp + 4], eax

		mov eax, _LINUX_SYS_SOCKET
		mov ebx, _LINUX_AF_INET
		mov ecx, _LINUX_SOCK_STREAM | _LINUX_SOCK_CLOEXEC
		xor edx, edx
		int 0x80
		test eax, eax
		js .ls_ret
		mov dword [esp + 24], eax

		mov dword [esp + 16], 1
		mov eax, _LINUX_SYS_SETSOCKOPT
		mov ebx, dword [esp + 24]
		mov ecx, _LINUX_SOL_SOCKET
		mov edx, _LINUX_SO_REUSEADDR
		lea esi, [esp + 16]
		mov edi, 4
		int 0x80
		test eax, eax
		js .ls_fail

		mov eax, dword [esp + 20]
		test eax, 1
		jz .ls_shared_done
		mov eax, _LINUX_SYS_SETSOCKOPT
		mov ebx, dword [esp + 24]
		mov ecx, _LINUX_SOL_SOCKET
		mov edx, _LINUX_SO_REUSEPORT
		lea esi, [esp + 16]
		mov edi, 4
		int 0x80
		test eax, eax
		js .ls_fail
	.ls_shared_done:
		mov eax, _LINUX_SYS_BIND
		mov ebx, dword [esp + 24]
		lea ecx, [esp + 0]
		mov edx, _SA_IN_SIZE
		int 0x80
		test eax, eax
		js .ls_fail

		mov eax, _LINUX_SYS_LISTEN
		mov ebx, dword [esp + 24]
		mov ecx, dword [esp + 56]
		int 0x80
		test eax, eax
		js .ls_fail
		mov eax, dword [esp + 24]
		jmp .ls_ret
	.ls_fail:
		mov dword [esp + 28], eax
		mov eax, _LINUX_SYS_CLOSE
		mov ebx, dword [esp + 24]
		int 0x80
		mov eax, dword [esp + 28]
	.ls_ret:
		add esp, 32
		pop edi
		pop esi
		pop ebx
		ret

		// tcp_listen6(addr, port, backlog): exclusive mode
		align 16
	tcp_listen6:
		xor eax, eax
		jmp _linux_v6_common

		align 16
	tcp_listen6_shared:
		mov eax, TCP_LISTEN_SHARED
		jmp _linux_v6_common

		align 16
	tcp_listen6_ex:
		mov eax, dword [esp + 16]
		// Fall through into the shared IPv6 listener body with mode in eax.
	_linux_v6_common:
		push ebx
		push esi
		push edi
		sub esp, 48
		// Stack locals: sa[0..27], opt[28], mode[32], fd[36], err[40].
		mov dword [esp + 32], eax
		xor eax, eax
		mov dword [esp + 0], eax
		mov dword [esp + 4], eax
		mov dword [esp + 8], eax
		mov dword [esp + 12], eax
		mov dword [esp + 16], eax
		mov dword [esp + 20], eax
		mov dword [esp + 24], eax
		mov word [esp + 0], _LINUX_AF_INET6
		movzx eax, word [esp + 68]
		bswap eax
		shr eax, 16
		mov word [esp + 2], ax
		mov edx, dword [esp + 64]
		test edx, edx
		jz .ls6_no_addr
		mov eax, dword [edx + 0]
		mov dword [esp + 8], eax
		mov eax, dword [edx + 4]
		mov dword [esp + 12], eax
		mov eax, dword [edx + 8]
		mov dword [esp + 16], eax
		mov eax, dword [edx + 12]
		mov dword [esp + 20], eax
	.ls6_no_addr:
		mov eax, _LINUX_SYS_SOCKET
		mov ebx, _LINUX_AF_INET6
		mov ecx, _LINUX_SOCK_STREAM | _LINUX_SOCK_CLOEXEC
		xor edx, edx
		int 0x80
		test eax, eax
		js .ls6_ret
		mov dword [esp + 36], eax

		mov dword [esp + 28], 1
		mov eax, _LINUX_SYS_SETSOCKOPT
		mov ebx, dword [esp + 36]
		mov ecx, _LINUX_SOL_SOCKET
		mov edx, _LINUX_SO_REUSEADDR
		lea esi, [esp + 28]
		mov edi, 4
		int 0x80
		test eax, eax
		js .ls6_fail

		mov eax, dword [esp + 32]
		test eax, 1
		jz .ls6_shared_done
		mov eax, _LINUX_SYS_SETSOCKOPT
		mov ebx, dword [esp + 36]
		mov ecx, _LINUX_SOL_SOCKET
		mov edx, _LINUX_SO_REUSEPORT
		lea esi, [esp + 28]
		mov edi, 4
		int 0x80
		test eax, eax
		js .ls6_fail
	.ls6_shared_done:
		mov eax, _LINUX_SYS_BIND
		mov ebx, dword [esp + 36]
		lea ecx, [esp + 0]
		mov edx, _SA_IN6_SIZE
		int 0x80
		test eax, eax
		js .ls6_fail

		mov eax, _LINUX_SYS_LISTEN
		mov ebx, dword [esp + 36]
		mov ecx, dword [esp + 72]
		int 0x80
		test eax, eax
		js .ls6_fail
		mov eax, dword [esp + 36]
		jmp .ls6_ret
	.ls6_fail:
		mov dword [esp + 40], eax
		mov eax, _LINUX_SYS_CLOSE
		mov ebx, dword [esp + 36]
		int 0x80
		mov eax, dword [esp + 40]
	.ls6_ret:
		add esp, 48
		pop edi
		pop esi
		pop ebx
		ret

		// local_port(fd) -> host-order u16 port or -errno
		align 16
	local_port:
		push ebx
		sub esp, 32
		// Stack locals: sa[0..27], slen[28].
		mov dword [esp + 28], _SA_IN6_SIZE
		mov eax, _LINUX_SYS_GETSOCKNAME
		mov ebx, dword [esp + 40]
		lea ecx, [esp + 0]
		lea edx, [esp + 28]
		int 0x80
		test eax, eax
		js .lp_ret
		movzx eax, word [esp + 2]
		bswap eax
		shr eax, 16
	.lp_ret:
		add esp, 32
		pop ebx
		ret

		// close(sock) -> 0 or -errno
		align 16
	close:
		push ebx
		mov eax, _LINUX_SYS_CLOSE
		mov ebx, dword [esp + 8]
		int 0x80
		pop ebx
		ret

	end

else
	assert 0
end
