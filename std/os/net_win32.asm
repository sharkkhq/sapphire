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

if_arch x86
	bits 64
end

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
																				contract init
																					inputs    none
																					outputs   abi.ret0
																					clobbers  abi.volatile, abi.lr, flags
																					stack_max 480
																					stack_net 0
																				end
																				contract cleanup
																					inputs    none
																					outputs   abi.ret0
																					clobbers  abi.volatile, abi.lr, flags
																					stack_max 48
																					stack_net 0
																				end
																				contract last_error
																					inputs    none
																					outputs   abi.ret0
																					clobbers  abi.volatile, abi.lr, flags
																					stack_max 48
																					stack_net 0
																				end
																				contract tcp_listen
																					inputs    abi.arg0, abi.arg1, abi.arg2
																					outputs   abi.ret0
																					clobbers  abi.volatile, abi.lr, flags
																					stack_max 144
																					stack_net 0
																				end
																				contract tcp_accept
																					inputs    abi.arg0, abi.arg1
																					outputs   abi.ret0
																					clobbers  abi.volatile, abi.lr, flags
																					stack_max 128
																					stack_net 0
																				end
																				contract tcp_connect
																					inputs    abi.arg0, abi.arg1
																					outputs   abi.ret0
																					clobbers  abi.volatile, abi.lr, flags
																					stack_max 144
																					stack_net 0
																				end
																				contract local_port
																					inputs    abi.arg0
																					outputs   abi.ret0
																					clobbers  abi.volatile, abi.lr, flags
																					stack_max 96
																					stack_net 0
																				end
																				contract send_all
																					inputs    abi.arg0, abi.arg1, abi.arg2
																					outputs   abi.ret0
																					clobbers  abi.volatile, abi.lr, flags
																					stack_max 96
																					stack_net 0
																				end
																				contract recv_some
																					inputs    abi.arg0, abi.arg1, abi.arg2
																					outputs   abi.ret0
																					clobbers  abi.volatile, abi.lr, flags
																					stack_max 48
																					stack_net 0
																				end
																				contract udp_socket
																					inputs    none
																					outputs   abi.ret0
																					clobbers  abi.volatile, abi.lr, flags
																					stack_max 48
																					stack_net 0
																				end
																				contract udp_bind
																					inputs    abi.arg0, abi.arg1, abi.arg2
																					outputs   abi.ret0
																					clobbers  abi.volatile, abi.lr, flags
																					stack_max 96
																					stack_net 0
																				end
																				contract udp_sendto
																					inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
																					outputs   abi.ret0
																					clobbers  abi.volatile, abi.lr, flags
																					stack_max 80
																					stack_net 0
																				end
																				contract udp_recvfrom
																					inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
																					outputs   abi.ret0
																					clobbers  abi.volatile, abi.lr, flags
																					stack_max 96
																					stack_net 0
																				end
																				contract poll
																					inputs    abi.arg0, abi.arg1, abi.arg2
																					outputs   abi.ret0
																					clobbers  abi.volatile, abi.lr, flags
																					stack_max 48
																					stack_net 0
																				end
																				contract set_nonblock
																					inputs    abi.arg0, abi.arg1
																					outputs   abi.ret0
																					clobbers  abi.volatile, abi.lr, flags
																					stack_max 80
																					stack_net 0
																				end
																				contract shutdown
																					inputs    abi.arg0, abi.arg1
																					outputs   abi.ret0
																					clobbers  abi.volatile, abi.lr, flags
																					stack_max 48
																					stack_net 0
																				end
																				contract close
																					inputs    abi.arg0
																					outputs   abi.ret0
																					clobbers  abi.volatile, abi.lr, flags
																					stack_max 48
																					stack_net 0
																				end
																				contract resolve_ipv4
																					inputs    abi.arg0
																					outputs   abi.ret0
																					clobbers  abi.volatile, abi.lr, flags
																					stack_max 144
																					stack_net 0
																				end

																				// ============================================================================
																				// Implementation Region
																				// ============================================================================
																				region text, align=16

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

																						// tcp_listen(w0=ipv4_net_u32, w1=port_host_u16, w2=backlog) -> x0=SOCKET or -1
																						align 4
																					tcp_listen:
																						frame save x29, x30, x19..x22, locals(sa: w32.SockAddrIn, one: u32) align 16
																							mov w19, w0
																							mov w20, w1
																							mov w21, w2

																							mov w0, w32.AF_INET
																							mov w1, w32.SOCK_STREAM
																							mov w2, w32.IPPROTO_TCP
																							call [iat_socket] using x8
																							cmp x0, -1
																							b.eq .ntl_ret
																							mov x22, x0

																							mov w9, 1
																							str w9, [sp, frame.one]
																							mov x0, x22
																							mov w1, w32.SOL_SOCKET
																							mov w2, w32.SO_REUSEADDR
																							add x3, sp, frame.one
																							mov w4, 4
																							call [iat_setsockopt] using x8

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
																							cbnz w0, .ntl_fail

																							mov x0, x22
																							mov w1, w21
																							call [iat_listen] using x8
																							cbnz w0, .ntl_fail

																							mov x0, x22
																							b .ntl_ret
																						.ntl_fail:
																							mov x0, x22
																							call [iat_closesocket] using x8
																							mov x0, -1
																						.ntl_ret:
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

																						// local_port(x0=sock) -> x0=host-order port u16 or -1
																						align 4
																					local_port:
																						frame save x29, x30, locals(sa: w32.SockAddrIn, slen: u32) align 16
																							mov w9, w32.SockAddrIn.SIZE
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

																						// udp_sendto(x0=sock, x1=buf, w2=len, x3=SockAddrIn*) -> x0=bytes_sent or -1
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

																						// udp_recvfrom(x0=sock, x1=buf, w2=len, x3=SockAddrIn*_or_0) -> x0=bytes_read or -1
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

																						// tcp_listen(ecx=ipv4_net_u32, edx=port_host_u16, r8d=backlog) -> rax=SOCKET or -1
																						align 16
																					tcp_listen:
																						frame save rbx, r12, r13, r14, outargs 48, locals(sa: w32.SockAddrIn, one: u32) align 16
																							mov r12d, ecx
																							mov r13d, edx
																							mov r14d, r8d

																							mov ecx, w32.AF_INET
																							mov edx, w32.SOCK_STREAM
																							mov r8d, w32.IPPROTO_TCP
																							call [iat_socket] // advise:contract iat_socket
																							cmp rax, -1
																							je .ntl_ret
																							mov rbx, rax

																							mov dword [rsp + frame.one], 1
																							mov rcx, rbx
																							mov edx, w32.SOL_SOCKET
																							mov r8d, w32.SO_REUSEADDR
																							lea r9, [rsp + frame.one]
																							mov dword [rsp + 32], 4
																							call [iat_setsockopt] // advise:contract iat_setsockopt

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
																							jnz .ntl_fail

																							mov rcx, rbx
																							mov edx, r14d
																							call [iat_listen] // advise:contract iat_listen
																							test eax, eax
																							jnz .ntl_fail

																							mov rax, rbx
																							jmp .ntl_ret
																						.ntl_fail:
																							mov rcx, rbx
																							call [iat_closesocket] // advise:contract iat_closesocket
																							mov rax, -1
																						.ntl_ret:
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

																						// local_port(rcx=sock) -> rax=host-order port u16 or -1
																						align 16
																					local_port:
																						frame outargs 32, locals(sa: w32.SockAddrIn, slen: u32) align 16
																							mov dword [rsp + frame.slen], w32.SockAddrIn.SIZE
																							lea rdx, [rsp + frame.sa]
																							lea r8,  [rsp + frame.slen]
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

																				region iat, align=8
																					emit wnet_iat
																				end

																				region idt, align=4
																					emit wnet_idt
																				end

																				region rdata, align=8
																					emit wnet_rdata
																				end
