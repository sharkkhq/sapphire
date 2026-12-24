// std/os/net_win32.asm — Layer 2: Dual-Arch Windows Winsock2 (ws2_32.dll) TCP, UDP, WSAPoll & DNS
// Targets: `win64_a64` and `win64_x64`.
// Dependencies: Layer 0 (std/abi/win32.asm) only. Zero hidden mutable globals.
// Emits 0 bytes on import. Caller emits regions explicitly:
//   .text  -> emit wnet.text
//   IAT    -> emit wnet.iat
//   IDT    -> emit wnet.idt
//   .rdata -> emit wnet.rdata

module_version 1, 0, 0

import "../abi/win32.asm" as w32

_SO_KEEPALIVE = 0x0008
_SO_SNDBUF    = 0x1001
_SO_RCVBUF    = 0x1002
_SO_ERROR     = 0x1007
_IPPROTO_IPV6 = 41
_IPV6_V6ONLY  = 27

_SO_EXCLUSIVEADDRUSE = 0xFFFFFFFB
_WSAEACCES           = 10013
_LISTEN_SHARE        = 1
_ERR_ADDR_IN_USE     = -98

// Win64 SOCKADDR_IN6 (28 bytes, IPv6)
struct SockAddrIn6
	sin6_family:   u16
	sin6_port:     u16
	sin6_flowinfo: u32
	sin6_addr:     u8[16]
	sin6_scope_id: u32
end
assert SockAddrIn6.SIZE == 28
assert SockAddrIn6.sin6_port == 2
assert SockAddrIn6.sin6_addr == 8

// Win64 ADDRINFOA (48 bytes)
struct AddrInfoA
	ai_flags:     i32
	ai_family:    i32
	ai_socktype:  i32
	ai_protocol:  i32
	ai_addrlen:   u64
	ai_canonname: u64
	ai_addr:      u64
	ai_next:      u64
end
assert AddrInfoA.SIZE == 48
assert AddrInfoA.ai_addr == 32

// ============================================================================
// Callback & Public Contracts
// ============================================================================
contract iat_WSAStartup
	callback
		inputs    abi.arg0, abi.arg1
		outputs   abi.ret0
		clobbers  abi.volatile, flags
		stack_max 0
		stack_net 0
	end
	contract iat_WSACleanup
		callback
			inputs    none
			outputs   abi.ret0
			clobbers  abi.volatile, flags
			stack_max 0
			stack_net 0
		end
		contract iat_WSAGetLastError
			callback
				inputs    none
				outputs   abi.ret0
				clobbers  abi.volatile, flags
				stack_max 0
				stack_net 0
			end
			contract iat_socket
				callback
					inputs    abi.arg0, abi.arg1, abi.arg2
					outputs   abi.ret0
					clobbers  abi.volatile, flags
					stack_max 0
					stack_net 0
				end
				contract iat_closesocket
					callback
						inputs    abi.arg0
						outputs   abi.ret0
						clobbers  abi.volatile, flags
						stack_max 0
						stack_net 0
					end
					contract iat_setsockopt
						callback
							inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
							outputs   abi.ret0
							clobbers  abi.volatile, flags
							stack_max 0
							stack_net 0
						end
						contract iat_getsockopt
							callback
								inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
								outputs   abi.ret0
								clobbers  abi.volatile, flags
								stack_max 0
								stack_net 0
							end
							contract iat_bind
								callback
									inputs    abi.arg0, abi.arg1, abi.arg2
									outputs   abi.ret0
									clobbers  abi.volatile, flags
									stack_max 0
									stack_net 0
								end
								contract iat_listen
									callback
										inputs    abi.arg0, abi.arg1
										outputs   abi.ret0
										clobbers  abi.volatile, flags
										stack_max 0
										stack_net 0
									end
									contract iat_accept
										callback
											inputs    abi.arg0, abi.arg1, abi.arg2
											outputs   abi.ret0
											clobbers  abi.volatile, flags
											stack_max 0
											stack_net 0
										end
										contract iat_connect
											callback
												inputs    abi.arg0, abi.arg1, abi.arg2
												outputs   abi.ret0
												clobbers  abi.volatile, flags
												stack_max 0
												stack_net 0
											end
											contract iat_getsockname
												callback
													inputs    abi.arg0, abi.arg1, abi.arg2
													outputs   abi.ret0
													clobbers  abi.volatile, flags
													stack_max 0
													stack_net 0
												end
												contract iat_send
													callback
														inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
														outputs   abi.ret0
														clobbers  abi.volatile, flags
														stack_max 0
														stack_net 0
													end
													contract iat_recv
														callback
															inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
															outputs   abi.ret0
															clobbers  abi.volatile, flags
															stack_max 0
															stack_net 0
														end
														contract iat_sendto
															callback
																inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
																outputs   abi.ret0
																clobbers  abi.volatile, flags
																stack_max 0
																stack_net 0
															end
															contract iat_recvfrom
																callback
																	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
																	outputs   abi.ret0
																	clobbers  abi.volatile, flags
																	stack_max 0
																	stack_net 0
																end
																contract iat_shutdown
																	callback
																		inputs    abi.arg0, abi.arg1
																		outputs   abi.ret0
																		clobbers  abi.volatile, flags
																		stack_max 0
																		stack_net 0
																	end
																	contract iat_ioctlsocket
																		callback
																			inputs    abi.arg0, abi.arg1, abi.arg2
																			outputs   abi.ret0
																			clobbers  abi.volatile, flags
																			stack_max 0
																			stack_net 0
																		end
																		contract iat_WSAPoll
																			callback
																				inputs    abi.arg0, abi.arg1, abi.arg2
																				outputs   abi.ret0
																				clobbers  abi.volatile, flags
																				stack_max 0
																				stack_net 0
																			end
																			contract iat_getaddrinfo
																				callback
																					inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
																					outputs   abi.ret0
																					clobbers  abi.volatile, flags
																					stack_max 0
																					stack_net 0
																				end
																				contract iat_freeaddrinfo
																					callback
																						inputs    abi.arg0
																						outputs   none
																						clobbers  abi.volatile, flags
																						stack_max 0
																						stack_net 0
																					end

																					// ---- Public Routine Contracts ----
																					// hydro: function init(): i32
																					contract init
																						inputs    none
																						outputs   abi.ret0
																						clobbers  abi.volatile, abi.lr, flags
																						stack_max 480
																						stack_net 0
																					end
																					// hydro: function cleanup(): i32
																					contract cleanup
																						inputs    none
																						outputs   abi.ret0
																						clobbers  abi.volatile, abi.lr, flags
																						stack_max 48
																						stack_net 0
																					end
																					// hydro: function last_error(): i32
																					contract last_error
																						inputs    none
																						outputs   abi.ret0
																						clobbers  abi.volatile, abi.lr, flags
																						stack_max 48
																						stack_net 0
																					end
																					// hydro: function tcp_listen(ipv4_net: u32, port_host: u16, backlog: i32): i64
																					contract tcp_listen
																						inputs    abi.arg0, abi.arg1, abi.arg2
																						outputs   abi.ret0
																						clobbers  abi.volatile, abi.lr, flags
																						stack_max 128
																						stack_net 0
																					end
																					// hydro: function tcp_listen_shared(ipv4_net: u32, port_host: u16, backlog: i32): i64
																					contract tcp_listen_shared
																						inputs    abi.arg0, abi.arg1, abi.arg2
																						outputs   abi.ret0
																						clobbers  abi.volatile, abi.lr, flags
																						stack_max 128
																						stack_net 0
																					end
																					// hydro: function tcp_listen_ex(ipv4_net: u32, port_host: u16, backlog: i32, mode: u32): i64
																					contract tcp_listen_ex
																						inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
																						outputs   abi.ret0
																						clobbers  abi.volatile, abi.lr, flags
																						stack_max 128
																						stack_net 0
																					end
																					// hydro: function tcp_listen6(addr: *const u8, port_host: u16, backlog: i32): i64
																					contract tcp_listen6
																						inputs    abi.arg0, abi.arg1, abi.arg2
																						outputs   abi.ret0
																						clobbers  abi.volatile, abi.lr, flags
																						stack_max 144
																						stack_net 0
																					end
																					// hydro: function tcp_listen6_shared(addr: *const u8, port_host: u16, backlog: i32): i64
																					contract tcp_listen6_shared
																						inputs    abi.arg0, abi.arg1, abi.arg2
																						outputs   abi.ret0
																						clobbers  abi.volatile, abi.lr, flags
																						stack_max 144
																						stack_net 0
																					end
																					// hydro: function tcp_listen6_ex(addr: *const u8, port_host: u16, backlog: i32, mode: u32): i64
																					contract tcp_listen6_ex
																						inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
																						outputs   abi.ret0
																						clobbers  abi.volatile, abi.lr, flags
																						stack_max 144
																						stack_net 0
																					end
																					// hydro: function tcp_accept(listen_fd: i64, nonblock: u32): i64
																					contract tcp_accept
																						inputs    abi.arg0, abi.arg1
																						outputs   abi.ret0
																						clobbers  abi.volatile, abi.lr, flags
																						stack_max 128
																						stack_net 0
																					end
																					// hydro: function tcp_accept_peer(listen_fd: i64, nonblock: u32, out_peer: *u8): i64
																					contract tcp_accept_peer
																						inputs    abi.arg0, abi.arg1, abi.arg2
																						outputs   abi.ret0
																						clobbers  abi.volatile, abi.lr, flags
																						stack_max 144
																						stack_net 0
																					end
																					// hydro: function tcp_connect(ipv4_net: u32, port_host: u16): i64
																					contract tcp_connect
																						inputs    abi.arg0, abi.arg1
																						outputs   abi.ret0
																						clobbers  abi.volatile, abi.lr, flags
																						stack_max 144
																						stack_net 0
																					end
																					// hydro: function tcp_connect_nonblock(ipv4_net: u32, port_host: u16): i64
																					contract tcp_connect_nonblock
																						inputs    abi.arg0, abi.arg1
																						outputs   abi.ret0
																						clobbers  abi.volatile, abi.lr, flags
																						stack_max 144
																						stack_net 0
																					end
																					// hydro: function socket_error(fd: i64): i64
																					contract socket_error
																						inputs    abi.arg0
																						outputs   abi.ret0
																						clobbers  abi.volatile, abi.lr, flags
																						stack_max 96
																						stack_net 0
																					end
																					// hydro: function local_port(fd: i64): i64
																					contract local_port
																						inputs    abi.arg0
																						outputs   abi.ret0
																						clobbers  abi.volatile, abi.lr, flags
																						stack_max 96
																						stack_net 0
																					end
																					// hydro: function set_sockopt(fd: i64, level: u32, optname: u32, val_i32: i32): i64
																					contract set_sockopt
																						inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
																						outputs   abi.ret0
																						clobbers  abi.volatile, abi.lr, flags
																						stack_max 96
																						stack_net 0
																					end
																					// hydro: function get_sockopt(fd: i64, level: u32, optname: u32, out_i32: *i32): i64
																					contract get_sockopt
																						inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
																						outputs   abi.ret0
																						clobbers  abi.volatile, abi.lr, flags
																						stack_max 96
																						stack_net 0
																					end
																					// hydro: function send_all(fd: i64, buf: *const u8, len: usize): isize
																					contract send_all
																						inputs    abi.arg0, abi.arg1, abi.arg2
																						outputs   abi.ret0
																						clobbers  abi.volatile, abi.lr, flags
																						stack_max 96
																						stack_net 0
																					end
																					// hydro: function send_some(fd: i64, buf: *const u8, len: usize): isize
																					contract send_some
																						inputs    abi.arg0, abi.arg1, abi.arg2
																						outputs   abi.ret0
																						clobbers  abi.volatile, abi.lr, flags
																						stack_max 48
																						stack_net 0
																					end
																					// hydro: function recv_some(fd: i64, buf: *u8, len: usize): isize
																					contract recv_some
																						inputs    abi.arg0, abi.arg1, abi.arg2
																						outputs   abi.ret0
																						clobbers  abi.volatile, abi.lr, flags
																						stack_max 48
																						stack_net 0
																					end
																					// hydro: function udp_socket(): i32
																					contract udp_socket
																						inputs    none
																						outputs   abi.ret0
																						clobbers  abi.volatile, abi.lr, flags
																						stack_max 48
																						stack_net 0
																					end
																					// hydro: function udp_bind(sock: i32, ipv4_net: u32, port_host: u16): i32
																					contract udp_bind
																						inputs    abi.arg0, abi.arg1, abi.arg2
																						outputs   abi.ret0
																						clobbers  abi.volatile, abi.lr, flags
																						stack_max 96
																						stack_net 0
																					end
																					// hydro: function udp_connect(sock: i32, ipv4_net: u32, port_host: u16): i32
																					contract udp_connect
																						inputs    abi.arg0, abi.arg1, abi.arg2
																						outputs   abi.ret0
																						clobbers  abi.volatile, abi.lr, flags
																						stack_max 96
																						stack_net 0
																					end
																					// hydro: function udp_sendto(sock: i32, buf: *const u8, len: usize, dst_addr: *const u8): isize
																					contract udp_sendto
																						inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
																						outputs   abi.ret0
																						clobbers  abi.volatile, abi.lr, flags
																						stack_max 80
																						stack_net 0
																					end
																					// hydro: function udp_recvfrom(sock: i32, buf: *u8, len: usize, src_addr: *u8): isize
																					contract udp_recvfrom
																						inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
																						outputs   abi.ret0
																						clobbers  abi.volatile, abi.lr, flags
																						stack_max 96
																						stack_net 0
																					end
																					// hydro: function udp_socket6(): i32
																					contract udp_socket6
																						inputs    none
																						outputs   abi.ret0
																						clobbers  abi.volatile, abi.lr, flags
																						stack_max 128
																						stack_net 0
																					end
																					// hydro: function udp_socket6_dual(): i32
																					contract udp_socket6_dual
																						inputs    none
																						outputs   abi.ret0
																						clobbers  abi.volatile, abi.lr, flags
																						stack_max 128
																						stack_net 0
																					end
																					// hydro: function udp_bind6(sock: i32, addr: *const u8, port_host: u16): i32
																					contract udp_bind6
																						inputs    abi.arg0, abi.arg1, abi.arg2
																						outputs   abi.ret0
																						clobbers  abi.volatile, abi.lr, flags
																						stack_max 160
																						stack_net 0
																					end
																					// hydro: function udp_connect6(sock: i32, addr: *const u8, port_host: u16): i32
																					contract udp_connect6
																						inputs    abi.arg0, abi.arg1, abi.arg2
																						outputs   abi.ret0
																						clobbers  abi.volatile, abi.lr, flags
																						stack_max 160
																						stack_net 0
																					end
																					// hydro: function udp_sendto6(sock: i32, buf: *const u8, len: usize, dst_addr: *const u8): isize
																					contract udp_sendto6
																						inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
																						outputs   abi.ret0
																						clobbers  abi.volatile, abi.lr, flags
																						stack_max 128
																						stack_net 0
																					end
																					// hydro: function udp_recvfrom6(sock: i32, buf: *u8, len: usize, src_addr: *u8): isize
																					contract udp_recvfrom6
																						inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
																						outputs   abi.ret0
																						clobbers  abi.volatile, abi.lr, flags
																						stack_max 144
																						stack_net 0
																					end
																					// hydro: function poll(fds: *u8, nfds: u32, timeout_ms: i32): i32
																					contract poll
																						inputs    abi.arg0, abi.arg1, abi.arg2
																						outputs   abi.ret0
																						clobbers  abi.volatile, abi.lr, flags
																						stack_max 48
																						stack_net 0
																					end
																					// hydro: function set_nonblock(fd: i64, enable: u32): i64
																					contract set_nonblock
																						inputs    abi.arg0, abi.arg1
																						outputs   abi.ret0
																						clobbers  abi.volatile, abi.lr, flags
																						stack_max 80
																						stack_net 0
																					end
																					// hydro: function shutdown(sock: i32, how: i32): i32
																					contract shutdown
																						inputs    abi.arg0, abi.arg1
																						outputs   abi.ret0
																						clobbers  abi.volatile, abi.lr, flags
																						stack_max 48
																						stack_net 0
																					end
																					// hydro: function close(sock: i32): i32
																					contract close
																						inputs    abi.arg0
																						outputs   abi.ret0
																						clobbers  abi.volatile, abi.lr, flags
																						stack_max 48
																						stack_net 0
																					end
																					// hydro: function resolve_ipv4(host_cstr: *const u8): i64
																					contract resolve_ipv4
																						inputs    abi.arg0
																						outputs   abi.ret0
																						clobbers  abi.volatile, abi.lr, flags
																						stack_max 144
																						stack_net 0
																					end

																					// Heap ownership: caller and worker each release exactly once. The worker
																					// never references caller storage and holds its own Winsock startup count.
																					struct _Lookup
																						released: u64
																						result: i64
																					end

																					contract _release_lookup
																						inputs    abi.arg0
																						outputs   none
																						clobbers  abi.volatile, abi.lr, flags
																						stack_max 64
																						stack_net 0
																					end

																					contract _lookup_worker
																						inputs    abi.arg0
																						outputs   abi.ret0
																						clobbers  abi.volatile, abi.lr, flags
																						stack_max 560
																						stack_net 0
																					end

																					// hydro: function resolve_ipv4_timeout(host_cstr: *const u8, timeout_ms: u32): i64
																					contract resolve_ipv4_timeout
																						inputs    abi.arg0, abi.arg1
																						outputs   abi.ret0
																						clobbers  abi.volatile, abi.lr, flags
																						stack_max 176
																						stack_net 0
																					end

																					// ============================================================================
																					// Implementation Region
																					// ============================================================================
																					region text, align=16

																					align 16
																					_release_lookup:
																						do
																							let a0 @ abi.arg0, t0 @ abi.t0, t1 @ abi.t1
																							frame save abi.lr, outargs 32, align 16
																								// Atomic exchange: the second release frees the request.
																								if_arch x86_64
																									mov @t0:32, 1
																									xchg dword [@a0], @t0:32
																								elseif_arch aarch64
																									mov w11, 1
																									.again:
																									ldaxr w9, [x0]
																									stlxr w10, w11, [x0]
																									cbnz w10, .again
																								end
																								if t0:32 ~= 0 then
																									addr @t1, iat_LocalFree
																									t1 = mem64[t1]
																									invoke_ind @t1 // advise:contract iat_LocalFree
																								end
																							end
																							ret
																						end

																					align 16
																					_lookup_worker:
																						do
																							let a0 @ abi.arg0, rv @ abi.ret0, job @ abi.s0
																							frame save abi.lr, abi.s0, outargs 32, align 16
																								job = a0
																								invoke init
																								if rv:32 == 0 then
																									a0 = job
																									a0 += _Lookup.SIZE
																									invoke resolve_ipv4
																									mem64[job + _Lookup.result] = rv
																									invoke cleanup
																								end
																								a0 = job
																								invoke _release_lookup
																								rv = 0
																							end
																							ret
																						end

																					align 16
																					resolve_ipv4_timeout:
																						do
																							let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
																							let rv @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
																							let host @ abi.s0, wait_ms @ abi.s1, job @ abi.s2, thread @ abi.s3, result @ abi.s4
																							frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, outargs 48, align 16
																								result = -110
																								if a1:32 == 0 then
																									goto .done
																								end
																								result = -1
																								if a0 == 0 then
																									goto .done
																								end
																								host = a0
																								wait_ms:32 = a1:32
																								// MAXDWORD means INFINITE to WaitForSingleObject.
																								t0 = -1
																								if wait_ms:32 == t0:32 then
																									wait_ms -= 1
																								end
																								a1 = 0
																								repeat
																									t0:32 = mem8[host + a1]
																									a1 += 1
																								until t0:32 == 0
																								thread = a1 // retain byte length including terminator across allocation
																								a1 += _Lookup.SIZE
																								a0 = 0
																								addr @t1, iat_LocalAlloc
																								t1 = mem64[t1]
																								invoke_ind @t1 // advise:contract iat_LocalAlloc
																								if rv == 0 then
																									goto .done
																								end
																								job = rv
																								t0 = 0
																								mem64[job + _Lookup.released] = t0
																								mem64[job + _Lookup.result] = result
																								a2 = job
																								a2 += _Lookup.SIZE
																								repeat
																									t1:32 = mem8[host + t0]
																									mem8[a2 + t0] = t1:32
																									t0 += 1
																								until t0 == thread

																								a0 = 0
																								a1 = 0
																								addr @a2, _lookup_worker
																								a3 = job
																								if_arch x86_64
																									mov qword [rsp + 32], 0
																									mov qword [rsp + 40], 0
																								elseif_arch aarch64
																									mov x4, 0
																									mov x5, 0
																								end
																								addr @t1, iat_CreateThread
																								t1 = mem64[t1]
																								invoke_ind @t1 // advise:contract iat_CreateThread
																								if rv == 0 then
																									a0 = job
																									addr @t1, iat_LocalFree
																									t1 = mem64[t1]
																									invoke_ind @t1 // advise:contract iat_LocalFree
																									goto .done
																								end
																								thread = rv
																								a0 = thread
																								a1 = wait_ms
																								addr @t1, iat_WaitForSingleObject
																								t1 = mem64[t1]
																								invoke_ind @t1 // advise:contract iat_WaitForSingleObject
																								if rv:32 == 0 then
																									result = mem64[job + _Lookup.result]
																								elseif rv:32 == 258 then
																									result = -110
																								end
																								a0 = thread
																								addr @t1, iat_CloseHandle
																								t1 = mem64[t1]
																								invoke_ind @t1 // advise:contract iat_CloseHandle
																								a0 = job
																								invoke _release_lookup
																								.done:
																								rv = result
																							end
																							ret
																						end

																					if_arch aarch64

																						// init() -> x0=0 on success, WSA error code on failure
																						align 4
																						init:
																							frame save x29, x30, locals(wsa: w32.WsaData) align 16
																								mov w0, w32.WINSOCK_VERSION_2_2
																								add x1, sp, frame.wsa
																								call [iat_WSAStartup] using x8
																								sxtw x0, w0
																							end
																							ret

																							align 4
																						cleanup:
																							frame save x29, x30 align 16
																								call [iat_WSACleanup] using x8
																								sxtw x0, w0
																							end
																							ret

																							align 4
																						last_error:
																							frame save x29, x30 align 16
																								call [iat_WSAGetLastError] using x8
																								sxtw x0, w0
																							end
																							ret

																							// tcp_listen(w0=ipv4_net_u32, w1=port_host_u16, w2=backlog) -> x0=SOCKET or -98/-1
																							align 4
																						tcp_listen:
																							mov w3, 0
																							b tcp_listen_ex

																							align 4
																						tcp_listen_shared:
																							mov w3, 1
																							b tcp_listen_ex

																							// tcp_listen_ex(w0=ipv4_net_u32, w1=port_host_u16, w2=backlog, w3=mode) -> x0=SOCKET or -98/-1
																							align 4
																						tcp_listen_ex:
																							frame save x29, x30, x19..x22, locals(sa: w32.SockAddrIn, opt: i32, mode: u32) align 16
																								mov w19, w0
																								mov w20, w1
																								mov w21, w2
																								str w3, [sp, frame.mode]

																								mov w0, w32.AF_INET
																								mov w1, w32.SOCK_STREAM
																								mov w2, w32.IPPROTO_TCP
																								call [iat_socket] using x8
																								cmp x0, -1
																								b.eq .ntl_ret
																								mov x22, x0

																								mov w9, 1
																								str w9, [sp, frame.opt]
																								ldr w9, [sp, frame.mode]
																								tst w9, 1
																								b.ne .ntl_shared
																								mov x0, x22
																								mov w1, w32.SOL_SOCKET
																								mov w2, _SO_EXCLUSIVEADDRUSE
																								add x3, sp, frame.opt
																								mov w4, 4
																								call [iat_setsockopt] using x8
																								cbnz w0, .ntl_fail
																								b .ntl_opts_ok
																							.ntl_shared:
																								mov x0, x22
																								mov w1, w32.SOL_SOCKET
																								mov w2, w32.SO_REUSEADDR
																								add x3, sp, frame.opt
																								mov w4, 4
																								call [iat_setsockopt] using x8
																								cbnz w0, .ntl_fail
																							.ntl_opts_ok:
																								str xzr, [sp, frame.sa + 0]
																								str xzr, [sp, frame.sa + 8]
																								mov w9, w32.AF_INET
																								strh w9, [sp, frame.sa + w32.SockAddrIn.sin_family]
																								rev16 w10, w20
																								strh w10, [sp, frame.sa + w32.SockAddrIn.sin_port]
																								str w19, [sp, frame.sa + w32.SockAddrIn.sin_addr]

																								mov x0, x22
																								add x1, sp, frame.sa
																								mov w2, w32.SockAddrIn.SIZE
																								call [iat_bind] using x8
																								cbnz w0, .ntl_bind_fail

																								mov x0, x22
																								mov w1, w21
																								call [iat_listen] using x8
																								cbnz w0, .ntl_bind_fail

																								mov x0, x22
																								b .ntl_ret
																							.ntl_bind_fail:
																								call [iat_WSAGetLastError] using x8
																								mov w9, w32.WSAEADDRINUSE
																								cmp w0, w9
																								b.eq .ntl_einuse
																								mov w9, _WSAEACCES
																								cmp w0, w9
																								b.ne .ntl_close_neg1
																							.ntl_einuse:
																								mov x19, _ERR_ADDR_IN_USE
																								b .ntl_close
																							.ntl_close_neg1:
																								mov x19, -1
																								b .ntl_close
																							.ntl_fail:
																								mov x19, -1
																							.ntl_close:
																								mov x0, x22
																								call [iat_closesocket] using x8
																								mov x0, x19
																							.ntl_ret:
																							end
																							ret

																							// tcp_listen6(w0=ipv6_addr_ptr_or_0, w1=port_host_u16, w2=backlog) -> x0=SOCKET or -98/-1
																							align 4
																						tcp_listen6:
																							mov w3, 0
																							b tcp_listen6_ex

																							align 4
																						tcp_listen6_shared:
																							mov w3, 1
																							b tcp_listen6_ex

																							// tcp_listen6_ex(x0=ipv6_addr_ptr_or_0, w1=port_host_u16, w2=backlog, w3=mode) -> x0=SOCKET or -98/-1
																							align 4
																						tcp_listen6_ex:
																							frame save x29, x30, x19..x22, locals(sa: SockAddrIn6, opt: i32, mode: u32) align 16
																								mov x19, x0
																								mov w20, w1
																								mov w21, w2
																								str w3, [sp, frame.mode]

																								mov w0, w32.AF_INET6
																								mov w1, w32.SOCK_STREAM
																								mov w2, w32.IPPROTO_TCP
																								call [iat_socket] using x8
																								cmp x0, -1
																								b.eq .ntl6_ret
																								mov x22, x0

																								mov w9, 1
																								str w9, [sp, frame.opt]
																								ldr w9, [sp, frame.mode]
																								tst w9, 1
																								b.ne .ntl6_shared
																								mov x0, x22
																								mov w1, w32.SOL_SOCKET
																								mov w2, _SO_EXCLUSIVEADDRUSE
																								add x3, sp, frame.opt
																								mov w4, 4
																								call [iat_setsockopt] using x8
																								cbnz w0, .ntl6_fail
																								b .ntl6_opts_ok
																							.ntl6_shared:
																								mov x0, x22
																								mov w1, w32.SOL_SOCKET
																								mov w2, w32.SO_REUSEADDR
																								add x3, sp, frame.opt
																								mov w4, 4
																								call [iat_setsockopt] using x8
																								cbnz w0, .ntl6_fail
																							.ntl6_opts_ok:
																								str xzr, [sp, frame.sa + 0]
																								str xzr, [sp, frame.sa + 8]
																								str xzr, [sp, frame.sa + 16]
																								str wzr, [sp, frame.sa + 24]
																								mov w9, w32.AF_INET6
																								strh w9, [sp, frame.sa + SockAddrIn6.sin6_family]
																								rev16 w10, w20
																								strh w10, [sp, frame.sa + SockAddrIn6.sin6_port]
																								cbz x19, .ntl6_no_addr
																								ldr x9, [x19]
																								ldr x10, [x19, 8]
																								str x9, [sp, frame.sa + SockAddrIn6.sin6_addr]
																								str x10, [sp, frame.sa + SockAddrIn6.sin6_addr + 8]
																							.ntl6_no_addr:
																								mov x0, x22
																								add x1, sp, frame.sa
																								mov w2, SockAddrIn6.SIZE
																								call [iat_bind] using x8
																								cbnz w0, .ntl6_bind_fail

																								mov x0, x22
																								mov w1, w21
																								call [iat_listen] using x8
																								cbnz w0, .ntl6_bind_fail

																								mov x0, x22
																								b .ntl6_ret
																							.ntl6_bind_fail:
																								call [iat_WSAGetLastError] using x8
																								mov w9, w32.WSAEADDRINUSE
																								cmp w0, w9
																								b.eq .ntl6_einuse
																								mov w9, _WSAEACCES
																								cmp w0, w9
																								b.ne .ntl6_close_neg1
																							.ntl6_einuse:
																								mov x19, _ERR_ADDR_IN_USE
																								b .ntl6_close
																							.ntl6_close_neg1:
																								mov x19, -1
																								b .ntl6_close
																							.ntl6_fail:
																								mov x19, -1
																							.ntl6_close:
																								mov x0, x22
																								call [iat_closesocket] using x8
																								mov x0, x19
																							.ntl6_ret:
																							end
																							ret

																							// tcp_accept(x0=listen_sock, w1=nonblock_bool) -> x0=client SOCKET or -1
																							align 4
																						tcp_accept:
																							frame save x29, x30, x19, x20, locals(one: u32) align 16
																								mov w19, w1
																								mov x1, 0
																								mov x2, 0
																								call [iat_accept] using x8
																								cmp x0, -1
																								b.eq .nta_ret
																								mov x20, x0

																								mov w9, 1
																								str w9, [sp, frame.one]
																								mov x0, x20
																								mov w1, w32.IPPROTO_TCP
																								mov w2, w32.TCP_NODELAY
																								add x3, sp, frame.one
																								mov w4, 4
																								call [iat_setsockopt] using x8

																								cbz w19, .nta_ok
																								mov x0, x20
																								movi w1, w32.FIONBIO
																								add x2, sp, frame.one
																								call [iat_ioctlsocket] using x8
																								cbz w0, .nta_ok
																								mov x0, x20
																								call [iat_closesocket] using x8
																								mov x0, -1
																								b .nta_ret
																							.nta_ok:
																								mov x0, x20
																							.nta_ret:
																							end
																							ret

																							// tcp_accept_peer(x0=listen_sock, w1=nonblock_bool, x2=out_peer_or_0) -> x0=client SOCKET or -1
																							align 4
																						tcp_accept_peer:
																							frame save x29, x30, x19, x20, locals(slen: u32, one: u32) align 16
																								mov w19, w1
																								mov x1, x2
																								cbz x1, .ntap_no_peer
																								mov w9, w32.SockAddrIn.SIZE
																								str w9, [sp, frame.slen]
																								add x2, sp, frame.slen
																								b .ntap_go
																							.ntap_no_peer:
																								mov x2, 0
																							.ntap_go:
																								call [iat_accept] using x8
																								cmp x0, -1
																								b.eq .ntap_ret
																								mov x20, x0

																								mov w9, 1
																								str w9, [sp, frame.one]
																								mov x0, x20
																								mov w1, w32.IPPROTO_TCP
																								mov w2, w32.TCP_NODELAY
																								add x3, sp, frame.one
																								mov w4, 4
																								call [iat_setsockopt] using x8

																								cbz w19, .ntap_ok
																								mov x0, x20
																								movi w1, w32.FIONBIO
																								add x2, sp, frame.one
																								call [iat_ioctlsocket] using x8
																								cbz w0, .ntap_ok
																								mov x0, x20
																								call [iat_closesocket] using x8
																								mov x0, -1
																								b .ntap_ret
																							.ntap_ok:
																								mov x0, x20
																							.ntap_ret:
																							end
																							ret

																							// tcp_connect(w0=ipv4_net_u32, w1=port_host_u16) -> x0=SOCKET or -1
																							align 4
																						tcp_connect:
																							frame save x29, x30, x19..x21, locals(sa: w32.SockAddrIn, one: u32) align 16
																								mov w19, w0
																								mov w20, w1

																								mov w0, w32.AF_INET
																								mov w1, w32.SOCK_STREAM
																								mov w2, w32.IPPROTO_TCP
																								call [iat_socket] using x8
																								cmp x0, -1
																								b.eq .ntc_ret
																								mov x21, x0

																								str xzr, [sp, frame.sa + 0]
																								str xzr, [sp, frame.sa + 8]
																								mov w9, w32.AF_INET
																								strh w9, [sp, frame.sa + w32.SockAddrIn.sin_family]
																								rev16 w10, w20
																								strh w10, [sp, frame.sa + w32.SockAddrIn.sin_port]
																								str w19, [sp, frame.sa + w32.SockAddrIn.sin_addr]

																								mov x0, x21
																								add x1, sp, frame.sa
																								mov w2, w32.SockAddrIn.SIZE
																								call [iat_connect] using x8
																								cbnz w0, .ntc_fail

																								mov w9, 1
																								str w9, [sp, frame.one]
																								mov x0, x21
																								mov w1, w32.IPPROTO_TCP
																								mov w2, w32.TCP_NODELAY
																								add x3, sp, frame.one
																								mov w4, 4
																								call [iat_setsockopt] using x8
																								mov x0, x21
																								b .ntc_ret
																							.ntc_fail:
																								mov x0, x21
																								call [iat_closesocket] using x8
																								mov x0, -1
																							.ntc_ret:
																							end
																							ret

																							// tcp_connect_nonblock(w0=ipv4_net_u32, w1=port_host_u16) -> x0=SOCKET (>=0 on immediate or WSAEWOULDBLOCK) or -1
																							align 4
																						tcp_connect_nonblock:
																							frame save x29, x30, x19..x21, locals(sa: w32.SockAddrIn, one: u32) align 16
																								mov w19, w0
																								mov w20, w1

																								mov w0, w32.AF_INET
																								mov w1, w32.SOCK_STREAM
																								mov w2, w32.IPPROTO_TCP
																								call [iat_socket] using x8
																								cmp x0, -1
																								b.eq .ntcn_ret
																								mov x21, x0

																								mov w9, 1
																								str w9, [sp, frame.one]
																								mov x0, x21
																								mov w1, w32.IPPROTO_TCP
																								mov w2, w32.TCP_NODELAY
																								add x3, sp, frame.one
																								mov w4, 4
																								call [iat_setsockopt] using x8

																								mov x0, x21
																								movi w1, w32.FIONBIO
																								add x2, sp, frame.one
																								call [iat_ioctlsocket] using x8
																								cbnz w0, .ntcn_fail

																								str xzr, [sp, frame.sa + 0]
																								str xzr, [sp, frame.sa + 8]
																								mov w9, w32.AF_INET
																								strh w9, [sp, frame.sa + w32.SockAddrIn.sin_family]
																								rev16 w10, w20
																								strh w10, [sp, frame.sa + w32.SockAddrIn.sin_port]
																								str w19, [sp, frame.sa + w32.SockAddrIn.sin_addr]

																								mov x0, x21
																								add x1, sp, frame.sa
																								mov w2, w32.SockAddrIn.SIZE
																								call [iat_connect] using x8
																								cbz w0, .ntcn_ok

																								call [iat_WSAGetLastError] using x8
																								movi w9, w32.WSAEWOULDBLOCK
																								cmp w0, w9
																								b.eq .ntcn_ok
																								movi w9, w32.WSAEINPROGRESS
																								cmp w0, w9
																								b.eq .ntcn_ok
																							.ntcn_fail:
																								mov x0, x21
																								call [iat_closesocket] using x8
																								mov x0, -1
																								b .ntcn_ret
																							.ntcn_ok:
																								mov x0, x21
																							.ntcn_ret:
																							end
																							ret

																							// socket_error(x0=sock) -> x0=0 on success, negative error code or -1 on failure
																							align 4
																						socket_error:
																							frame save x29, x30, locals(err: i32, optlen: u32) align 16
																								str wzr, [sp, frame.err]
																								mov w9, 4
																								str w9, [sp, frame.optlen]
																								mov w1, w32.SOL_SOCKET
																								mov w2, _SO_ERROR
																								add x3, sp, frame.err
																								add x4, sp, frame.optlen
																								call [iat_getsockopt] using x8
																								cbnz w0, .nse_fail
																								ldrsw x0, [sp, frame.err]
																								cmp x0, 0
																								b.le .nse_ret
																								neg x0, x0
																								b .nse_ret
																							.nse_fail:
																								mov x0, -1
																							.nse_ret:
																							end
																							ret

																							// local_port(x0=sock) -> x0=host-order port u16 or -1
																							align 4
																						local_port:
																							frame save x29, x30, locals(sa: SockAddrIn6, slen: u32) align 16
																								mov w9, SockAddrIn6.SIZE
																								str w9, [sp, frame.slen]
																								add x1, sp, frame.sa
																								add x2, sp, frame.slen
																								call [iat_getsockname] using x8
																								cbnz w0, .nsp_fail
																								ldrh w9, [sp, frame.sa + w32.SockAddrIn.sin_port]
																								rev16 w0, w9
																								uxth w0, w0
																								b .nsp_ret
																							.nsp_fail:
																								mov x0, -1
																							.nsp_ret:
																							end
																							ret

																							// set_sockopt(x0=sock, w1=level, w2=optname, w3=val_i32) -> x0=0 or -1
																							align 4
																						set_sockopt:
																							frame save x29, x30, locals(val: i32) align 16
																								str w3, [sp, frame.val]
																								add x3, sp, frame.val
																								mov w4, 4
																								call [iat_setsockopt] using x8
																								sxtw x0, w0
																							end
																							ret

																							// get_sockopt(x0=sock, w1=level, w2=optname, x3=out_i32_ptr) -> x0=0 or -1
																							align 4
																						get_sockopt:
																							cbz x3, .ngso_inval
																							frame save x29, x30, locals(optlen: u32) align 16
																								mov w9, 4
																								str w9, [sp, frame.optlen]
																								add x4, sp, frame.optlen
																								call [iat_getsockopt] using x8
																								sxtw x0, w0
																							end
																							ret
																						.ngso_inval:
																							mov x0, -1
																							ret

																							// send_all(x0=sock, x1=buf, x2=len) -> x0=total_sent or -1
																							align 4
																						send_all:
																							frame save x29, x30, x19..x22 align 16
																								mov x19, x0
																								mov x20, x1
																								mov x21, x2
																								mov x22, x2
																							.nsa_lp:
																								cbz x21, .nsa_ok
																								movi x9, 0x40000000
																								cmp x21, x9
																								csel x2, x21, x9, lo
																								mov x0, x19
																								mov x1, x20
																								mov w3, 0
																								call [iat_send] using x8
																								sxtw x0, w0
																								cmp x0, 0
																								b.le .nsa_err
																								add x20, x20, x0
																								sub x21, x21, x0
																								b .nsa_lp
																							.nsa_ok:
																								mov x0, x22
																								b .nsa_ret
																							.nsa_err:
																								mov x0, -1
																							.nsa_ret:
																							end
																							ret

																							// send_some(x0=sock, x1=buf, x2=len) -> x0=bytes_sent or -1
																							align 4
																						send_some:
																							frame save x29, x30 align 16
																								movi x9, 0x40000000
																								cmp x2, x9
																								csel x2, x2, x9, lo
																								mov w3, 0
																								call [iat_send] using x8
																								sxtw x0, w0
																							end
																							ret

																							// recv_some(x0=sock, x1=buf, x2=len) -> x0=bytes_read, 0=EOF, -1=error
																							align 4
																						recv_some:
																							frame save x29, x30 align 16
																								mov w3, 0
																								call [iat_recv] using x8
																								sxtw x0, w0
																							end
																							ret

																							// udp_socket() -> x0=SOCKET or -1
																							align 4
																						udp_socket:
																							mov w0, w32.AF_INET
																							mov w1, w32.SOCK_DGRAM
																							mov w2, w32.IPPROTO_UDP
																							tail [iat_socket] using x8

																							// udp_bind(x0=sock, w1=ipv4_net_u32, w2=port_host_u16) -> x0=0 or -1
																							align 4
																						udp_bind:
																							frame save x29, x30, locals(sa: w32.SockAddrIn) align 16
																								str xzr, [sp, frame.sa + 0]
																								str xzr, [sp, frame.sa + 8]
																								mov w9, w32.AF_INET
																								strh w9, [sp, frame.sa + w32.SockAddrIn.sin_family]
																								rev16 w10, w2
																								strh w10, [sp, frame.sa + w32.SockAddrIn.sin_port]
																								str w1, [sp, frame.sa + w32.SockAddrIn.sin_addr]
																								add x1, sp, frame.sa
																								mov w2, w32.SockAddrIn.SIZE
																								call [iat_bind] using x8
																								sxtw x0, w0
																							end
																							ret

																							// udp_connect(x0=sock, w1=ipv4_net_u32, w2=port_host_u16) -> x0=0 or -1
																							align 4
																						udp_connect:
																							frame save x29, x30, locals(sa: w32.SockAddrIn) align 16
																								str xzr, [sp, frame.sa + 0]
																								str xzr, [sp, frame.sa + 8]
																								mov w9, w32.AF_INET
																								strh w9, [sp, frame.sa + w32.SockAddrIn.sin_family]
																								rev16 w10, w2
																								strh w10, [sp, frame.sa + w32.SockAddrIn.sin_port]
																								str w1, [sp, frame.sa + w32.SockAddrIn.sin_addr]
																								add x1, sp, frame.sa
																								mov w2, w32.SockAddrIn.SIZE
																								call [iat_connect] using x8
																								sxtw x0, w0
																							end
																							ret

																							// udp_sendto(x0=sock, x1=buf, x2=len, x3=SockAddrIn*) -> x0=bytes_sent or -1
																							align 4
																						udp_sendto:
																							frame save x29, x30 align 16
																								mov x4, x3
																								mov w3, 0
																								mov w5, w32.SockAddrIn.SIZE
																								call [iat_sendto] using x8
																								sxtw x0, w0
																							end
																							ret

																							// udp_recvfrom(x0=sock, x1=buf, x2=len, x3=SockAddrIn*_or_0) -> x0=bytes_read or -1
																							align 4
																						udp_recvfrom:
																							frame save x29, x30, locals(slen: u32) align 16
																								mov x4, x3
																								mov w3, 0
																								cbz x4, .nur_no
																								mov w9, w32.SockAddrIn.SIZE
																								str w9, [sp, frame.slen]
																								add x5, sp, frame.slen
																								b .nur_go
																							.nur_no:
																								mov x5, 0
																							.nur_go:
																								call [iat_recvfrom] using x8
																								sxtw x0, w0
																							end
																							ret

																							// udp_socket6() -> x0=SOCKET or -1 (AF_INET6, IPV6_V6ONLY=1)
																							align 4
																						udp_socket6:
																							frame save x29, x30, x19, locals(opt: i32) align 16
																								mov w0, w32.AF_INET6
																								mov w1, w32.SOCK_DGRAM
																								mov w2, w32.IPPROTO_UDP
																								call [iat_socket] using x8
																								cmp x0, -1
																								b.eq .nus6_ret
																								mov x19, x0
																								mov w9, 1
																								str w9, [sp, frame.opt]
																								mov x0, x19
																								mov w1, _IPPROTO_IPV6
																								mov w2, _IPV6_V6ONLY
																								add x3, sp, frame.opt
																								mov w4, 4
																								call [iat_setsockopt] using x8
																								cbnz w0, .nus6_fail
																								mov x0, x19
																								b .nus6_ret
																							.nus6_fail:
																								mov x0, x19
																								call [iat_closesocket] using x8
																								mov x0, -1
																							.nus6_ret:
																							end
																							ret

																							// udp_socket6_dual() -> x0=SOCKET or -1 (AF_INET6, IPV6_V6ONLY=0)
																							align 4
																						udp_socket6_dual:
																							frame save x29, x30, x19, locals(opt: i32) align 16
																								mov w0, w32.AF_INET6
																								mov w1, w32.SOCK_DGRAM
																								mov w2, w32.IPPROTO_UDP
																								call [iat_socket] using x8
																								cmp x0, -1
																								b.eq .nus6d_ret
																								mov x19, x0
																								mov w9, 0
																								str w9, [sp, frame.opt]
																								mov x0, x19
																								mov w1, _IPPROTO_IPV6
																								mov w2, _IPV6_V6ONLY
																								add x3, sp, frame.opt
																								mov w4, 4
																								call [iat_setsockopt] using x8
																								cbnz w0, .nus6d_fail
																								mov x0, x19
																								b .nus6d_ret
																							.nus6d_fail:
																								mov x0, x19
																								call [iat_closesocket] using x8
																								mov x0, -1
																							.nus6d_ret:
																							end
																							ret

																							// udp_bind6(x0=sock, x1=ipv6_addr_ptr_or_0, w2=port_host_u16) -> x0=0 or -1
																							align 4
																						udp_bind6:
																							frame save x29, x30, x19, locals(sa: SockAddrIn6) align 16
																								mov x19, x0
																								str xzr, [sp, frame.sa + 0]
																								str xzr, [sp, frame.sa + 8]
																								str xzr, [sp, frame.sa + 16]
																								str wzr, [sp, frame.sa + 24]
																								mov w9, w32.AF_INET6
																								strh w9, [sp, frame.sa + SockAddrIn6.sin6_family]
																								rev16 w10, w2
																								strh w10, [sp, frame.sa + SockAddrIn6.sin6_port]
																								cbz x1, .nb6_no_addr
																								ldr x9, [x1]
																								ldr x10, [x1, 8]
																								str x9, [sp, frame.sa + SockAddrIn6.sin6_addr]
																								str x10, [sp, frame.sa + SockAddrIn6.sin6_addr + 8]
																							.nb6_no_addr:
																								mov x0, x19
																								add x1, sp, frame.sa
																								mov w2, SockAddrIn6.SIZE
																								call [iat_bind] using x8
																								sxtw x0, w0
																							end
																							ret

																							// udp_connect6(x0=sock, x1=ipv6_addr_ptr_or_0, w2=port_host_u16) -> x0=0 or -1
																							align 4
																						udp_connect6:
																							frame save x29, x30, x19, locals(sa: SockAddrIn6) align 16
																								mov x19, x0
																								str xzr, [sp, frame.sa + 0]
																								str xzr, [sp, frame.sa + 8]
																								str xzr, [sp, frame.sa + 16]
																								str wzr, [sp, frame.sa + 24]
																								mov w9, w32.AF_INET6
																								strh w9, [sp, frame.sa + SockAddrIn6.sin6_family]
																								rev16 w10, w2
																								strh w10, [sp, frame.sa + SockAddrIn6.sin6_port]
																								cbz x1, .nc6_no_addr
																								ldr x9, [x1]
																								ldr x10, [x1, 8]
																								str x9, [sp, frame.sa + SockAddrIn6.sin6_addr]
																								str x10, [sp, frame.sa + SockAddrIn6.sin6_addr + 8]
																							.nc6_no_addr:
																								mov x0, x19
																								add x1, sp, frame.sa
																								mov w2, SockAddrIn6.SIZE
																								call [iat_connect] using x8
																								sxtw x0, w0
																							end
																							ret

																							// udp_sendto6(x0=sock, x1=buf, x2=len, x3=SockAddrIn6*) -> x0=bytes_sent or -1
																							align 4
																						udp_sendto6:
																							frame save x29, x30 align 16
																								mov x4, x3
																								mov w3, 0
																								mov w5, SockAddrIn6.SIZE
																								call [iat_sendto] using x8
																								sxtw x0, w0
																							end
																							ret

																							// udp_recvfrom6(x0=sock, x1=buf, x2=len, x3=SockAddrIn6*_or_0) -> x0=bytes_read or -1
																							align 4
																						udp_recvfrom6:
																							frame save x29, x30, locals(slen: u32) align 16
																								mov x4, x3
																								mov w3, 0
																								cbz x4, .nur6_no
																								mov w9, SockAddrIn6.SIZE
																								str w9, [sp, frame.slen]
																								add x5, sp, frame.slen
																								b .nur6_go
																							.nur6_no:
																								mov x5, 0
																							.nur6_go:
																								call [iat_recvfrom] using x8
																								sxtw x0, w0
																							end
																							ret

																							// poll(x0=WsaPollFd*, w1=nfds, w2=timeout_ms) -> x0=ready_cnt or -1
																							align 4
																						poll:
																							frame save x29, x30 align 16
																								call [iat_WSAPoll] using x8
																								sxtw x0, w0
																							end
																							ret

																							// set_nonblock(x0=sock, w1=enabled_bool) -> x0=0 or -1
																							align 4
																						set_nonblock:
																							frame save x29, x30, locals(mode: u32) align 16
																								cmp w1, 0
																								cset w9, ne
																								str w9, [sp, frame.mode]
																								movi w1, w32.FIONBIO
																								add x2, sp, frame.mode
																								call [iat_ioctlsocket] using x8
																								sxtw x0, w0
																							end
																							ret

																							align 4
																						shutdown:
																							frame save x29, x30 align 16
																								call [iat_shutdown] using x8
																								sxtw x0, w0
																							end
																							ret

																							align 4
																						close:
																							frame save x29, x30 align 16
																								call [iat_closesocket] using x8
																								sxtw x0, w0
																							end
																							ret

																							// resolve_ipv4(x0=host_cstr) -> x0=net-order u32 IPv4 (>= 0) or -1
																							align 4
																						resolve_ipv4:
																							frame save x29, x30, x19, locals(hints: AddrInfoA, res: u64) align 16
																								// Zero 48-byte AddrInfoA (6 qwords)
																								add x9, sp, frame.hints
																								mov x10, 6
																							.nri_z:
																								str xzr, [x9], 8
																								subs x10, x10, 1
																								b.ne .nri_z
																								mov w9, w32.AF_INET
																								str w9, [sp, frame.hints + AddrInfoA.ai_family]
																								str xzr, [sp, frame.res]

																								mov x1, 0                       // pServiceName = NULL
																								add x2, sp, frame.hints
																								add x3, sp, frame.res
																								call [iat_getaddrinfo] using x8
																								cbnz w0, .nri_fail
																								ldr x19, [sp, frame.res]
																								cbz x19, .nri_fail
																								ldr x9, [x19, AddrInfoA.ai_addr]
																								cbz x9, .nri_free_fail
																								ldr w9, [x9, w32.SockAddrIn.sin_addr]
																								mov x0, x19
																								mov w19, w9                     // save u32 net-order IPv4 (zero-extended)
																								call [iat_freeaddrinfo] using x8
																								mov w0, w19
																								b .nri_ret
																							.nri_free_fail:
																								mov x0, x19
																								call [iat_freeaddrinfo] using x8
																							.nri_fail:
																								mov x0, -1
																							.nri_ret:
																							end
																							ret

																						elseif_arch x86_64

																							// init() -> rax=0 on success, WSA error code on failure
																							align 16
																						init:
																							frame outargs 32, locals(wsa: w32.WsaData) align 16
																								mov ecx, w32.WINSOCK_VERSION_2_2
																								lea rdx, [rsp + frame.wsa]
																								call [iat_WSAStartup] // advise:contract iat_WSAStartup
																								movsxd rax, eax
																							end
																							ret

																							align 16
																						cleanup:
																							frame outargs 32 align 16
																								call [iat_WSACleanup] // advise:contract iat_WSACleanup
																								movsxd rax, eax
																							end
																							ret

																							align 16
																						last_error:
																							frame outargs 32 align 16
																								call [iat_WSAGetLastError] // advise:contract iat_WSAGetLastError
																								movsxd rax, eax
																							end
																							ret

																							// tcp_listen(ecx=ipv4_net_u32, edx=port_host_u16, r8d=backlog) -> rax=SOCKET or -98/-1
																							align 16
																						tcp_listen:
																							xor r9d, r9d
																							jmp tcp_listen_ex

																							align 16
																						tcp_listen_shared:
																							mov r9d, 1
																							jmp tcp_listen_ex

																							// tcp_listen_ex(ecx=ipv4_net_u32, edx=port_host_u16, r8d=backlog, r9d=mode) -> rax=SOCKET or -98/-1
																							align 16
																						tcp_listen_ex:
																							frame save rbx, r12, r13, r14, outargs 48, locals(sa: w32.SockAddrIn, opt: i32, mode: u32) align 16
																								mov r12d, ecx
																								mov r13d, edx
																								mov r14d, r8d
																								mov dword [rsp + frame.mode], r9d

																								mov ecx, w32.AF_INET
																								mov edx, w32.SOCK_STREAM
																								mov r8d, w32.IPPROTO_TCP
																								call [iat_socket] // advise:contract iat_socket
																								cmp rax, -1
																								je .ntl_ret
																								mov rbx, rax

																								mov dword [rsp + frame.opt], 1
																								mov eax, [rsp + frame.mode]
																								test eax, 1
																								jnz .ntl_shared
																								mov rcx, rbx
																								mov edx, w32.SOL_SOCKET
																								mov r8d, _SO_EXCLUSIVEADDRUSE
																								lea r9, [rsp + frame.opt]
																								mov dword [rsp + 32], 4
																								call [iat_setsockopt] // advise:contract iat_setsockopt
																								test eax, eax
																								jnz .ntl_fail
																								jmp .ntl_opts_ok
																							.ntl_shared:
																								mov rcx, rbx
																								mov edx, w32.SOL_SOCKET
																								mov r8d, w32.SO_REUSEADDR
																								lea r9, [rsp + frame.opt]
																								mov dword [rsp + 32], 4
																								call [iat_setsockopt] // advise:contract iat_setsockopt
																								test eax, eax
																								jnz .ntl_fail
																							.ntl_opts_ok:
																								mov qword [rsp + frame.sa + 0], 0
																								mov qword [rsp + frame.sa + 8], 0
																								mov word [rsp + frame.sa + w32.SockAddrIn.sin_family], w32.AF_INET
																								mov eax, r13d
																								bswap eax
																								shr eax, 16
																								mov [rsp + frame.sa + w32.SockAddrIn.sin_port], ax
																								mov [rsp + frame.sa + w32.SockAddrIn.sin_addr], r12d

																								mov rcx, rbx
																								lea rdx, [rsp + frame.sa]
																								mov r8d, w32.SockAddrIn.SIZE
																								call [iat_bind] // advise:contract iat_bind
																								test eax, eax
																								jnz .ntl_bind_fail

																								mov rcx, rbx
																								mov edx, r14d
																								call [iat_listen] // advise:contract iat_listen
																								test eax, eax
																								jnz .ntl_bind_fail

																								mov rax, rbx
																								jmp .ntl_ret
																							.ntl_bind_fail:
																								call [iat_WSAGetLastError] // advise:contract iat_WSAGetLastError
																								cmp eax, w32.WSAEADDRINUSE
																								je .ntl_einuse
																								cmp eax, _WSAEACCES
																								jne .ntl_close_neg1
																							.ntl_einuse:
																								mov r12, _ERR_ADDR_IN_USE
																								jmp .ntl_close
																							.ntl_close_neg1:
																								mov r12, -1
																								jmp .ntl_close
																							.ntl_fail:
																								mov r12, -1
																							.ntl_close:
																								mov rcx, rbx
																								call [iat_closesocket] // advise:contract iat_closesocket
																								mov rax, r12
																							.ntl_ret:
																							end
																							ret

																							// tcp_listen6(rcx=ipv6_addr_ptr_or_0, edx=port_host_u16, r8d=backlog) -> rax=SOCKET or -98/-1
																							align 16
																						tcp_listen6:
																							xor r9d, r9d
																							jmp tcp_listen6_ex

																							align 16
																						tcp_listen6_shared:
																							mov r9d, 1
																							jmp tcp_listen6_ex

																							// tcp_listen6_ex(rcx=ipv6_addr_ptr_or_0, edx=port_host_u16, r8d=backlog, r9d=mode) -> rax=SOCKET or -98/-1
																							align 16
																						tcp_listen6_ex:
																							frame save rbx, r12, r13, r14, outargs 48, locals(sa: SockAddrIn6, opt: i32, mode: u32) align 16
																								mov r12, rcx
																								mov r13d, edx
																								mov r14d, r8d
																								mov dword [rsp + frame.mode], r9d

																								mov ecx, w32.AF_INET6
																								mov edx, w32.SOCK_STREAM
																								mov r8d, w32.IPPROTO_TCP
																								call [iat_socket] // advise:contract iat_socket
																								cmp rax, -1
																								je .ntl6_ret
																								mov rbx, rax

																								mov dword [rsp + frame.opt], 1
																								mov eax, [rsp + frame.mode]
																								test eax, 1
																								jnz .ntl6_shared
																								mov rcx, rbx
																								mov edx, w32.SOL_SOCKET
																								mov r8d, _SO_EXCLUSIVEADDRUSE
																								lea r9, [rsp + frame.opt]
																								mov dword [rsp + 32], 4
																								call [iat_setsockopt] // advise:contract iat_setsockopt
																								test eax, eax
																								jnz .ntl6_fail
																								jmp .ntl6_opts_ok
																							.ntl6_shared:
																								mov rcx, rbx
																								mov edx, w32.SOL_SOCKET
																								mov r8d, w32.SO_REUSEADDR
																								lea r9, [rsp + frame.opt]
																								mov dword [rsp + 32], 4
																								call [iat_setsockopt] // advise:contract iat_setsockopt
																								test eax, eax
																								jnz .ntl6_fail
																							.ntl6_opts_ok:
																								mov qword [rsp + frame.sa + 0], 0
																								mov qword [rsp + frame.sa + 8], 0
																								mov qword [rsp + frame.sa + 16], 0
																								mov dword [rsp + frame.sa + 24], 0
																								mov word [rsp + frame.sa + SockAddrIn6.sin6_family], w32.AF_INET6
																								mov eax, r13d
																								bswap eax
																								shr eax, 16
																								mov [rsp + frame.sa + SockAddrIn6.sin6_port], ax
																								test r12, r12
																								jz .ntl6_no_addr
																								mov rax, [r12]
																								mov [rsp + frame.sa + SockAddrIn6.sin6_addr], rax
																								mov rax, [r12 + 8]
																								mov [rsp + frame.sa + SockAddrIn6.sin6_addr + 8], rax
																							.ntl6_no_addr:
																								mov rcx, rbx
																								lea rdx, [rsp + frame.sa]
																								mov r8d, SockAddrIn6.SIZE
																								call [iat_bind] // advise:contract iat_bind
																								test eax, eax
																								jnz .ntl6_bind_fail

																								mov rcx, rbx
																								mov edx, r14d
																								call [iat_listen] // advise:contract iat_listen
																								test eax, eax
																								jnz .ntl6_bind_fail

																								mov rax, rbx
																								jmp .ntl6_ret
																							.ntl6_bind_fail:
																								call [iat_WSAGetLastError] // advise:contract iat_WSAGetLastError
																								cmp eax, w32.WSAEADDRINUSE
																								je .ntl6_einuse
																								cmp eax, _WSAEACCES
																								jne .ntl6_close_neg1
																							.ntl6_einuse:
																								mov r12, _ERR_ADDR_IN_USE
																								jmp .ntl6_close
																							.ntl6_close_neg1:
																								mov r12, -1
																								jmp .ntl6_close
																							.ntl6_fail:
																								mov r12, -1
																							.ntl6_close:
																								mov rcx, rbx
																								call [iat_closesocket] // advise:contract iat_closesocket
																								mov rax, r12
																							.ntl6_ret:
																							end
																							ret

																							// tcp_accept(rcx=listen_sock, edx=nonblock_bool) -> rax=client SOCKET or -1
																							align 16
																						tcp_accept:
																							frame save rbx, r12, outargs 48, locals(one: u32) align 16
																								mov r12d, edx
																								xor edx, edx
																								xor r8d, r8d
																								call [iat_accept] // advise:contract iat_accept
																								cmp rax, -1
																								je .nta_ret
																								mov rbx, rax

																								mov dword [rsp + frame.one], 1
																								mov rcx, rbx
																								mov edx, w32.IPPROTO_TCP
																								mov r8d, w32.TCP_NODELAY
																								lea r9, [rsp + frame.one]
																								mov dword [rsp + 32], 4
																								call [iat_setsockopt] // advise:contract iat_setsockopt

																								test r12d, r12d
																								jz .nta_ok
																								mov rcx, rbx
																								mov edx, w32.FIONBIO
																								lea r8, [rsp + frame.one]
																								call [iat_ioctlsocket] // advise:contract iat_ioctlsocket
																								test eax, eax
																								jz .nta_ok
																								mov rcx, rbx
																								call [iat_closesocket] // advise:contract iat_closesocket
																								mov rax, -1
																								jmp .nta_ret
																							.nta_ok:
																								mov rax, rbx
																							.nta_ret:
																							end
																							ret

																							// tcp_accept_peer(rcx=listen_sock, edx=nonblock_bool, r8=out_peer_or_0) -> rax=client SOCKET or -1
																							align 16
																						tcp_accept_peer:
																							frame save rbx, r12, outargs 48, locals(slen: u32, one: u32) align 16
																								mov r12d, edx
																								mov rdx, r8
																								test rdx, rdx
																								jz .ntap_no_peer
																								mov dword [rsp + frame.slen], w32.SockAddrIn.SIZE
																								lea r8, [rsp + frame.slen]
																								jmp .ntap_go
																							.ntap_no_peer:
																								xor r8d, r8d
																							.ntap_go:
																								call [iat_accept] // advise:contract iat_accept
																								cmp rax, -1
																								je .ntap_ret
																								mov rbx, rax

																								mov dword [rsp + frame.one], 1
																								mov rcx, rbx
																								mov edx, w32.IPPROTO_TCP
																								mov r8d, w32.TCP_NODELAY
																								lea r9, [rsp + frame.one]
																								mov dword [rsp + 32], 4
																								call [iat_setsockopt] // advise:contract iat_setsockopt

																								test r12d, r12d
																								jz .ntap_ok
																								mov rcx, rbx
																								mov edx, w32.FIONBIO
																								lea r8, [rsp + frame.one]
																								call [iat_ioctlsocket] // advise:contract iat_ioctlsocket
																								test eax, eax
																								jz .ntap_ok
																								mov rcx, rbx
																								call [iat_closesocket] // advise:contract iat_closesocket
																								mov rax, -1
																								jmp .ntap_ret
																							.ntap_ok:
																								mov rax, rbx
																							.ntap_ret:
																							end
																							ret

																							// tcp_connect(ecx=ipv4_net_u32, edx=port_host_u16) -> rax=SOCKET or -1
																							align 16
																						tcp_connect:
																							frame save rbx, r12, r13, outargs 48, locals(sa: w32.SockAddrIn, one: u32) align 16
																								mov r12d, ecx
																								mov r13d, edx

																								mov ecx, w32.AF_INET
																								mov edx, w32.SOCK_STREAM
																								mov r8d, w32.IPPROTO_TCP
																								call [iat_socket] // advise:contract iat_socket
																								cmp rax, -1
																								je .ntc_ret
																								mov rbx, rax

																								mov qword [rsp + frame.sa + 0], 0
																								mov qword [rsp + frame.sa + 8], 0
																								mov word [rsp + frame.sa + w32.SockAddrIn.sin_family], w32.AF_INET
																								mov eax, r13d
																								bswap eax
																								shr eax, 16
																								mov [rsp + frame.sa + w32.SockAddrIn.sin_port], ax
																								mov [rsp + frame.sa + w32.SockAddrIn.sin_addr], r12d

																								mov rcx, rbx
																								lea rdx, [rsp + frame.sa]
																								mov r8d, w32.SockAddrIn.SIZE
																								call [iat_connect] // advise:contract iat_connect
																								test eax, eax
																								jnz .ntc_fail

																								mov dword [rsp + frame.one], 1
																								mov rcx, rbx
																								mov edx, w32.IPPROTO_TCP
																								mov r8d, w32.TCP_NODELAY
																								lea r9, [rsp + frame.one]
																								mov dword [rsp + 32], 4
																								call [iat_setsockopt] // advise:contract iat_setsockopt
																								mov rax, rbx
																								jmp .ntc_ret
																							.ntc_fail:
																								mov rcx, rbx
																								call [iat_closesocket] // advise:contract iat_closesocket
																								mov rax, -1
																							.ntc_ret:
																							end
																							ret

																							// tcp_connect_nonblock(ecx=ipv4_net_u32, edx=port_host_u16) -> rax=SOCKET (>=0 on immediate or WSAEWOULDBLOCK) or -1
																							align 16
																						tcp_connect_nonblock:
																							frame save rbx, r12, r13, outargs 48, locals(sa: w32.SockAddrIn, one: u32) align 16
																								mov r12d, ecx
																								mov r13d, edx

																								mov ecx, w32.AF_INET
																								mov edx, w32.SOCK_STREAM
																								mov r8d, w32.IPPROTO_TCP
																								call [iat_socket] // advise:contract iat_socket
																								cmp rax, -1
																								je .ntcn_ret
																								mov rbx, rax

																								mov dword [rsp + frame.one], 1
																								mov rcx, rbx
																								mov edx, w32.IPPROTO_TCP
																								mov r8d, w32.TCP_NODELAY
																								lea r9, [rsp + frame.one]
																								mov dword [rsp + 32], 4
																								call [iat_setsockopt] // advise:contract iat_setsockopt

																								mov rcx, rbx
																								mov edx, w32.FIONBIO
																								lea r8, [rsp + frame.one]
																								call [iat_ioctlsocket] // advise:contract iat_ioctlsocket
																								test eax, eax
																								jnz .ntcn_fail

																								mov qword [rsp + frame.sa + 0], 0
																								mov qword [rsp + frame.sa + 8], 0
																								mov word [rsp + frame.sa + w32.SockAddrIn.sin_family], w32.AF_INET
																								mov eax, r13d
																								bswap eax
																								shr eax, 16
																								mov [rsp + frame.sa + w32.SockAddrIn.sin_port], ax
																								mov [rsp + frame.sa + w32.SockAddrIn.sin_addr], r12d

																								mov rcx, rbx
																								lea rdx, [rsp + frame.sa]
																								mov r8d, w32.SockAddrIn.SIZE
																								call [iat_connect] // advise:contract iat_connect
																								test eax, eax
																								jz .ntcn_ok

																								call [iat_WSAGetLastError] // advise:contract iat_WSAGetLastError
																								cmp eax, w32.WSAEWOULDBLOCK
																								je .ntcn_ok
																								cmp eax, w32.WSAEINPROGRESS
																								je .ntcn_ok
																							.ntcn_fail:
																								mov rcx, rbx
																								call [iat_closesocket] // advise:contract iat_closesocket
																								mov rax, -1
																								jmp .ntcn_ret
																							.ntcn_ok:
																								mov rax, rbx
																							.ntcn_ret:
																							end
																							ret

																							// socket_error(rcx=sock) -> rax=0 on success, negative error code or -1 on failure
																							align 16
																						socket_error:
																							frame outargs 48, locals(err: i32, optlen: u32) align 16
																								mov dword [rsp + frame.err], 0
																								mov dword [rsp + frame.optlen], 4
																								mov edx, w32.SOL_SOCKET
																								mov r8d, _SO_ERROR
																								lea r9, [rsp + frame.err]
																								lea rax, [rsp + frame.optlen]
																								mov [rsp + 32], rax
																								call [iat_getsockopt] // advise:contract iat_getsockopt
																								test eax, eax
																								jnz .nse_fail
																								movsxd rax, dword [rsp + frame.err]
																								test rax, rax
																								jle .nse_ret
																								neg rax
																								jmp .nse_ret
																							.nse_fail:
																								mov rax, -1
																							.nse_ret:
																							end
																							ret

																							// local_port(rcx=sock) -> rax=host-order port u16 or -1
																							align 16
																						local_port:
																							frame outargs 32, locals(sa: SockAddrIn6, slen: u32) align 16
																								mov dword [rsp + frame.slen], SockAddrIn6.SIZE
																								lea rdx, [rsp + frame.sa]
																								lea r8, [rsp + frame.slen]
																								call [iat_getsockname] // advise:contract iat_getsockname
																								test eax, eax
																								jnz .nsp_fail
																								movzx eax, word [rsp + frame.sa + w32.SockAddrIn.sin_port]
																								bswap eax
																								shr eax, 16
																								jmp .nsp_ret
																							.nsp_fail:
																								mov rax, -1
																							.nsp_ret:
																							end
																							ret

																							// set_sockopt(rcx=sock, edx=level, r8d=optname, r9d=val_i32) -> rax=0 or -1
																							align 16
																						set_sockopt:
																							frame outargs 48, locals(val: i32) align 16
																								mov [rsp + frame.val], r9d
																								lea r9, [rsp + frame.val]
																								mov dword [rsp + 32], 4
																								call [iat_setsockopt] // advise:contract iat_setsockopt
																								movsxd rax, eax
																							end
																							ret

																							// get_sockopt(rcx=sock, edx=level, r8d=optname, r9=out_i32_ptr) -> rax=0 or -1
																							align 16
																						get_sockopt:
																							test r9, r9
																							jz .ngso_inval
																							frame outargs 48, locals(optlen: u32) align 16
																								mov dword [rsp + frame.optlen], 4
																								lea rax, [rsp + frame.optlen]
																								mov [rsp + 32], rax
																								call [iat_getsockopt] // advise:contract iat_getsockopt
																								movsxd rax, eax
																							end
																							ret
																						.ngso_inval:
																							mov rax, -1
																							ret

																							// send_all(rcx=sock, rdx=buf, r8=len) -> rax=total_sent or -1
																							align 16
																						send_all:
																							frame save rbx, r12, r13, r14, outargs 32 align 16
																								mov rbx, rcx
																								mov r12, rdx
																								mov r13, r8
																								mov r14, r8
																							.nsa_lp:
																								test r13, r13
																								jz .nsa_ok
																								mov r8d, 0x40000000
																								cmp r13, r8
																								cmovb r8, r13
																								mov rcx, rbx
																								mov rdx, r12
																								xor r9d, r9d
																								call [iat_send] // advise:contract iat_send
																								movsxd rax, eax
																								test rax, rax
																								jle .nsa_err
																								add r12, rax
																								sub r13, rax
																								jmp .nsa_lp
																							.nsa_ok:
																								mov rax, r14
																								jmp .nsa_ret
																							.nsa_err:
																								mov rax, -1
																							.nsa_ret:
																							end
																							ret

																							// send_some(rcx=sock, rdx=buf, r8=len) -> rax=bytes_sent or -1
																							align 16
																						send_some:
																							frame outargs 32 align 16
																								mov eax, 0x40000000
																								cmp r8, rax
																								cmova r8, rax
																								xor r9d, r9d
																								call [iat_send] // advise:contract iat_send
																								movsxd rax, eax
																							end
																							ret

																							// recv_some(rcx=sock, rdx=buf, r8=len) -> rax=bytes_read, 0=EOF, -1=error
																							align 16
																						recv_some:
																							frame outargs 32 align 16
																								xor r9d, r9d
																								call [iat_recv] // advise:contract iat_recv
																								movsxd rax, eax
																							end
																							ret

																							// udp_socket() -> rax=SOCKET or -1
																							align 16
																						udp_socket:
																							frame outargs 32 align 16
																								mov ecx, w32.AF_INET
																								mov edx, w32.SOCK_DGRAM
																								mov r8d, w32.IPPROTO_UDP
																								call [iat_socket] // advise:contract iat_socket
																							end
																							ret

																							// udp_bind(rcx=sock, edx=ipv4_net_u32, r8d=port_host_u16) -> rax=0 or -1
																							align 16
																						udp_bind:
																							frame outargs 32, locals(sa: w32.SockAddrIn) align 16
																								mov qword [rsp + frame.sa + 0], 0
																								mov qword [rsp + frame.sa + 8], 0
																								mov word [rsp + frame.sa + w32.SockAddrIn.sin_family], w32.AF_INET
																								mov eax, r8d
																								bswap eax
																								shr eax, 16
																								mov [rsp + frame.sa + w32.SockAddrIn.sin_port], ax
																								mov [rsp + frame.sa + w32.SockAddrIn.sin_addr], edx
																								lea rdx, [rsp + frame.sa]
																								mov r8d, w32.SockAddrIn.SIZE
																								call [iat_bind] // advise:contract iat_bind
																								movsxd rax, eax
																							end
																							ret

																							// udp_connect(rcx=sock, edx=ipv4_net_u32, r8d=port_host_u16) -> rax=0 or -1
																							align 16
																						udp_connect:
																							frame outargs 32, locals(sa: w32.SockAddrIn) align 16
																								mov qword [rsp + frame.sa + 0], 0
																								mov qword [rsp + frame.sa + 8], 0
																								mov word [rsp + frame.sa + w32.SockAddrIn.sin_family], w32.AF_INET
																								mov eax, r8d
																								bswap eax
																								shr eax, 16
																								mov [rsp + frame.sa + w32.SockAddrIn.sin_port], ax
																								mov [rsp + frame.sa + w32.SockAddrIn.sin_addr], edx
																								lea rdx, [rsp + frame.sa]
																								mov r8d, w32.SockAddrIn.SIZE
																								call [iat_connect] // advise:contract iat_connect
																								movsxd rax, eax
																							end
																							ret

																							// udp_sendto(rcx=sock, rdx=buf, r8d=len, r9=SockAddrIn*) -> rax=bytes_sent or -1
																							align 16
																						udp_sendto:
																							frame outargs 48 align 16
																								mov [rsp + 32], r9
																								mov dword [rsp + 40], w32.SockAddrIn.SIZE
																								xor r9d, r9d
																								call [iat_sendto] // advise:contract iat_sendto
																								movsxd rax, eax
																							end
																							ret

																							// udp_recvfrom(rcx=sock, rdx=buf, r8d=len, r9=SockAddrIn*_or_0) -> rax=bytes_read or -1
																							align 16
																						udp_recvfrom:
																							frame outargs 48, locals(slen: u32) align 16
																								mov [rsp + 32], r9
																								test r9, r9
																								jz .nur_no
																								mov dword [rsp + frame.slen], w32.SockAddrIn.SIZE
																								lea rax, [rsp + frame.slen]
																								mov [rsp + 40], rax
																								jmp .nur_go
																							.nur_no:
																								mov qword [rsp + 40], 0
																							.nur_go:
																								xor r9d, r9d
																								call [iat_recvfrom] // advise:contract iat_recvfrom
																								movsxd rax, eax
																							end
																							ret

																							// udp_socket6() -> rax=SOCKET or -1 (AF_INET6, IPV6_V6ONLY=1)
																							align 16
																						udp_socket6:
																							frame save rbx, outargs 48, locals(opt: i32) align 16
																								mov dword [rsp + frame.opt], 1
																								mov ecx, w32.AF_INET6
																								mov edx, w32.SOCK_DGRAM
																								mov r8d, w32.IPPROTO_UDP
																								call [iat_socket] // advise:contract iat_socket
																								cmp rax, -1
																								je .nus6_ret
																								mov rbx, rax
																								mov rcx, rbx
																								mov edx, _IPPROTO_IPV6
																								mov r8d, _IPV6_V6ONLY
																								lea r9, [rsp + frame.opt]
																								mov dword [rsp + 32], 4
																								call [iat_setsockopt] // advise:contract iat_setsockopt
																								test eax, eax
																								jnz .nus6_fail
																								mov rax, rbx
																								jmp .nus6_ret
																							.nus6_fail:
																								mov rcx, rbx
																								call [iat_closesocket] // advise:contract iat_closesocket
																								mov rax, -1
																							.nus6_ret:
																							end
																							ret

																							// udp_socket6_dual() -> rax=SOCKET or -1 (AF_INET6, IPV6_V6ONLY=0)
																							align 16
																						udp_socket6_dual:
																							frame save rbx, outargs 48, locals(opt: i32) align 16
																								mov dword [rsp + frame.opt], 0
																								mov ecx, w32.AF_INET6
																								mov edx, w32.SOCK_DGRAM
																								mov r8d, w32.IPPROTO_UDP
																								call [iat_socket] // advise:contract iat_socket
																								cmp rax, -1
																								je .nus6d_ret
																								mov rbx, rax
																								mov rcx, rbx
																								mov edx, _IPPROTO_IPV6
																								mov r8d, _IPV6_V6ONLY
																								lea r9, [rsp + frame.opt]
																								mov dword [rsp + 32], 4
																								call [iat_setsockopt] // advise:contract iat_setsockopt
																								test eax, eax
																								jnz .nus6d_fail
																								mov rax, rbx
																								jmp .nus6d_ret
																							.nus6d_fail:
																								mov rcx, rbx
																								call [iat_closesocket] // advise:contract iat_closesocket
																								mov rax, -1
																							.nus6d_ret:
																							end
																							ret

																							// udp_bind6(rcx=sock, rdx=ipv6_addr_ptr_or_0, r8d=port_host_u16) -> rax=0 or -1
																							align 16
																						udp_bind6:
																							frame outargs 32, locals(sa: SockAddrIn6) align 16
																								mov qword [rsp + frame.sa + 0], 0
																								mov qword [rsp + frame.sa + 8], 0
																								mov qword [rsp + frame.sa + 16], 0
																								mov dword [rsp + frame.sa + 24], 0
																								mov word [rsp + frame.sa + SockAddrIn6.sin6_family], w32.AF_INET6
																								mov eax, r8d
																								bswap eax
																								shr eax, 16
																								mov [rsp + frame.sa + SockAddrIn6.sin6_port], ax
																								test rdx, rdx
																								jz .nb6_no_addr
																								mov rax, [rdx]
																								mov [rsp + frame.sa + SockAddrIn6.sin6_addr], rax
																								mov rax, [rdx + 8]
																								mov [rsp + frame.sa + SockAddrIn6.sin6_addr + 8], rax
																							.nb6_no_addr:
																								lea rdx, [rsp + frame.sa]
																								mov r8d, SockAddrIn6.SIZE
																								call [iat_bind] // advise:contract iat_bind
																								movsxd rax, eax
																							end
																							ret

																							// udp_connect6(rcx=sock, rdx=ipv6_addr_ptr_or_0, r8d=port_host_u16) -> rax=0 or -1
																							align 16
																						udp_connect6:
																							frame outargs 32, locals(sa: SockAddrIn6) align 16
																								mov qword [rsp + frame.sa + 0], 0
																								mov qword [rsp + frame.sa + 8], 0
																								mov qword [rsp + frame.sa + 16], 0
																								mov dword [rsp + frame.sa + 24], 0
																								mov word [rsp + frame.sa + SockAddrIn6.sin6_family], w32.AF_INET6
																								mov eax, r8d
																								bswap eax
																								shr eax, 16
																								mov [rsp + frame.sa + SockAddrIn6.sin6_port], ax
																								test rdx, rdx
																								jz .nc6_no_addr
																								mov rax, [rdx]
																								mov [rsp + frame.sa + SockAddrIn6.sin6_addr], rax
																								mov rax, [rdx + 8]
																								mov [rsp + frame.sa + SockAddrIn6.sin6_addr + 8], rax
																							.nc6_no_addr:
																								lea rdx, [rsp + frame.sa]
																								mov r8d, SockAddrIn6.SIZE
																								call [iat_connect] // advise:contract iat_connect
																								movsxd rax, eax
																							end
																							ret

																							// udp_sendto6(rcx=sock, rdx=buf, r8d=len, r9=SockAddrIn6*) -> rax=bytes_sent or -1
																							align 16
																						udp_sendto6:
																							frame outargs 48 align 16
																								mov [rsp + 32], r9
																								mov dword [rsp + 40], SockAddrIn6.SIZE
																								xor r9d, r9d
																								call [iat_sendto] // advise:contract iat_sendto
																								movsxd rax, eax
																							end
																							ret

																							// udp_recvfrom6(rcx=sock, rdx=buf, r8d=len, r9=SockAddrIn6*_or_0) -> rax=bytes_read or -1
																							align 16
																						udp_recvfrom6:
																							frame outargs 48, locals(slen: u32) align 16
																								mov [rsp + 32], r9
																								test r9, r9
																								jz .nur6_no
																								mov dword [rsp + frame.slen], SockAddrIn6.SIZE
																								lea rax, [rsp + frame.slen]
																								mov [rsp + 40], rax
																								jmp .nur6_go
																							.nur6_no:
																								mov qword [rsp + 40], 0
																							.nur6_go:
																								xor r9d, r9d
																								call [iat_recvfrom] // advise:contract iat_recvfrom
																								movsxd rax, eax
																							end
																							ret

																							// poll(rcx=WsaPollFd*, edx=nfds, r8d=timeout_ms) -> rax=ready_cnt or -1
																							align 16
																						poll:
																							frame outargs 32 align 16
																								call [iat_WSAPoll] // advise:contract iat_WSAPoll
																								movsxd rax, eax
																							end
																							ret

																							// set_nonblock(rcx=sock, edx=enabled_bool) -> rax=0 or -1
																							align 16
																						set_nonblock:
																							frame outargs 32, locals(mode: u32) align 16
																								test edx, edx
																								setnz al
																								movzx eax, al
																								mov [rsp + frame.mode], eax
																								mov edx, w32.FIONBIO
																								lea r8, [rsp + frame.mode]
																								call [iat_ioctlsocket] // advise:contract iat_ioctlsocket
																								movsxd rax, eax
																							end
																							ret

																							align 16
																						shutdown:
																							frame outargs 32 align 16
																								call [iat_shutdown] // advise:contract iat_shutdown
																								movsxd rax, eax
																							end
																							ret

																							align 16
																						close:
																							frame outargs 32 align 16
																								call [iat_closesocket] // advise:contract iat_closesocket
																								movsxd rax, eax
																							end
																							ret

																							// resolve_ipv4(rcx=host_cstr) -> rax=net-order u32 IPv4 (>= 0) or -1
																							align 16
																						resolve_ipv4:
																							frame save rbx, outargs 32, locals(hints: AddrInfoA, res: u64) align 16
																								mov qword [rsp + frame.hints + 0], 0
																								mov qword [rsp + frame.hints + 8], 0
																								mov qword [rsp + frame.hints + 16], 0
																								mov qword [rsp + frame.hints + 24], 0
																								mov qword [rsp + frame.hints + 32], 0
																								mov qword [rsp + frame.hints + 40], 0
																								mov dword [rsp + frame.hints + AddrInfoA.ai_family], w32.AF_INET
																								mov qword [rsp + frame.res], 0

																								xor edx, edx
																								lea r8, [rsp + frame.hints]
																								lea r9, [rsp + frame.res]
																								call [iat_getaddrinfo] // advise:contract iat_getaddrinfo
																								test eax, eax
																								jnz .nri_fail
																								mov rax, [rsp + frame.res]
																								test rax, rax
																								jz .nri_fail
																								mov rdx, [rax + AddrInfoA.ai_addr]
																								test rdx, rdx
																								jz .nri_free_fail
																								mov ebx, [rdx + w32.SockAddrIn.sin_addr]
																								mov rcx, rax
																								call [iat_freeaddrinfo] // advise:contract iat_freeaddrinfo
																								mov eax, ebx                    // zero-extended 32-bit net-order IPv4
																								jmp .nri_ret
																							.nri_free_fail:
																								mov rcx, rax
																								call [iat_freeaddrinfo] // advise:contract iat_freeaddrinfo
																							.nri_fail:
																								mov rax, -1
																							.nri_ret:
																							end
																							ret

																						else
																							assert 0
																					end

																					end

																					// ---- Composable PE32+ Import Regions for ws2_32.dll ----
																					dll_import wnet, "ws2_32.dll"
																						WSAStartup
																						WSACleanup
																						WSAGetLastError
																						socket
																						closesocket
																						setsockopt
																						getsockopt
																						bind
																						listen
																						accept
																						connect
																						getsockname
																						send
																						recv
																						sendto
																						recvfrom
																						shutdown
																						ioctlsocket
																						WSAPoll
																						getaddrinfo
																						freeaddrinfo
																					end

																					dll_import lookup, "kernel32.dll"
																						LocalAlloc
																						LocalFree
																						CreateThread
																						WaitForSingleObject
																						CloseHandle
																					end

																					region iat, align=8
																						emit wnet_iat
																						emit lookup_iat
																					end

																					region idt, align=4
																						emit wnet_idt
																						emit lookup_idt
																					end

																					region rdata, align=8
																						emit wnet_rdata
																						emit lookup_rdata
																					end

																					contract iat_LocalAlloc
																						callback
																							inputs    abi.arg0, abi.arg1
																							outputs   abi.ret0
																							clobbers  abi.volatile, flags
																							stack_max 0
																							stack_net 0
																						end

																						contract iat_LocalFree
																							callback
																								inputs    abi.arg0
																								outputs   abi.ret0
																								clobbers  abi.volatile, flags
																								stack_max 0
																								stack_net 0
																							end

																							contract iat_CreateThread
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

																									contract iat_CloseHandle
																										callback
																											inputs    abi.arg0
																											outputs   abi.ret0
																											clobbers  abi.volatile, flags
																											stack_max 0
																											stack_net 0
																										end
