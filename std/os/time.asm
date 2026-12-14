// std/os/time.asm — Layer 2: Unified Cross-OS Monotonic/Realtime Clocks & High-Res Sleep
// Targets: `sysv_x64`, `aapcs64`, `darwin_a64`, `darwin_x64`, `win64_x64`, `win64_a64`.
// Dispatches to:
//   - Linux  (`sysv_x64`, `aapcs64`)       -> SYS_CLOCK_GETTIME / SYS_CLOCK_NANOSLEEP
//   - macOS  (`darwin_a64`, `darwin_x64`)  -> std/os/darwin.asm + SYS_GETTIMEOFDAY / SYS_SELECT
//   - Win64  (`win64_x64`, `win64_a64`)    -> KERNEL32.dll QPC/QPF, GetSystemTimePreciseAsFileTime,
//                                             CreateWaitableTimerExW (high-res) with Sleep fallback
// Emits 0 bytes on import, pin-safe (r15 / x28), zero SIMD.
// Caller emits `text` (and `iat`/`idt`/`rdata` on win64).
//
// Common Cross-OS API (all 6 targets):
//   clock_monotonic_ns()                      -> u64 nanoseconds
//   clock_realtime_ns()                       -> u64 UTC Unix epoch nanoseconds
//   sleep_ns(duration_ns: u64)                -> i64 (0 or -errno)
//   sleep_until_ns(deadline_monotonic_ns: u64) -> i64 (0 or -errno)

module_version 1, 0, 0

if_abi linux
	import "../abi/linux.asm" as sys

	_CLOCK_REALTIME = 0
	_TIMER_ABSTIME  = 1

	if_arch aarch64
		_SYS_CLOCK_NANOSLEEP = 115
	elseif_arch x86
		_SYS_CLOCK_NANOSLEEP = 230
	else
		assert 0
	end

	// hydro: function clock_monotonic_ns(): u64
	contract clock_monotonic_ns
		inputs    none
		outputs   abi.ret0
		clobbers  abi.arg0, abi.arg1, abi.t0, abi.t1, abi.syscall_clobbers, flags
		stack_max 32
		stack_net 0
	end

	// hydro: function clock_realtime_ns(): u64
	contract clock_realtime_ns
		inputs    none
		outputs   abi.ret0
		clobbers  abi.arg0, abi.arg1, abi.t0, abi.t1, abi.syscall_clobbers, flags
		stack_max 32
		stack_net 0
	end

	// hydro: function sleep_ns(duration_ns: u64): i64
	contract sleep_ns
		inputs    abi.arg0
		outputs   abi.ret0
		clobbers  abi.volatile_gp, abi.syscall_clobbers, flags
		stack_max 64
		stack_net 0
	end

	// hydro: function sleep_until_ns(deadline_monotonic_ns: u64): i64
	contract sleep_until_ns
		inputs    abi.arg0
		outputs   abi.ret0
		clobbers  abi.volatile_gp, abi.syscall_clobbers, flags
		stack_max 48
		stack_net 0
	end

	region text, align=16

	align 4
	// clock_monotonic_ns() -> ret0=monotonic nanoseconds (or 0 on syscall error)
	clock_monotonic_ns:
		do
			let clk_id @ abi.arg0, ts_ptr @ abi.arg1
			let sec @ abi.t0, nsec @ abi.t1
			let result @ abi.ret0

			frame locals(ts: sys.Timespec), align 16
				clk_id = sys.CLOCK_MONOTONIC
				addr_stack @ts_ptr, frame.ts
				sys_trap sys.SYS_CLOCK_GETTIME
				if result == 0 then
					sec = mem64[stack + frame.ts + sys.Timespec.tv_sec]
					nsec = mem64[stack + frame.ts + sys.Timespec.tv_nsec]
					movi @ts_ptr, 1000000000
					sec *= ts_ptr
					sec += nsec
					result = sec
				else
					result = 0
				end
			end
			ret
		end

	align 4
	// clock_realtime_ns() -> ret0=UTC Unix epoch nanoseconds (or 0 on syscall error)
	clock_realtime_ns:
		do
			let clk_id @ abi.arg0, ts_ptr @ abi.arg1
			let sec @ abi.t0, nsec @ abi.t1
			let result @ abi.ret0

			frame locals(ts: sys.Timespec), align 16
				clk_id = _CLOCK_REALTIME
				addr_stack @ts_ptr, frame.ts
				sys_trap sys.SYS_CLOCK_GETTIME
				if result == 0 then
					sec = mem64[stack + frame.ts + sys.Timespec.tv_sec]
					nsec = mem64[stack + frame.ts + sys.Timespec.tv_nsec]
					movi @ts_ptr, 1000000000
					sec *= ts_ptr
					sec += nsec
					result = sec
				else
					result = 0
				end
			end
			ret
		end

	align 4
	// sleep_ns(duration_ns: u64) -> ret0=0 on success or -errno
	sleep_ns:
		do
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
			let t0 @ abi.t0, t1 @ abi.t1, res @ abi.ret0

			if a0 == 0 then
				res = 0
				ret
			end

			frame locals(req: sys.Timespec, rem: sys.Timespec), align 16
				if_arch aarch64
					movi x4, 1000000000
					udiv x5, x0, x4
					msub x6, x5, x4, x0
					str x5, [sp, frame.req + sys.Timespec.tv_sec]
					str x6, [sp, frame.req + sys.Timespec.tv_nsec]
				elseif_arch x86
					mov rax, rdi
					xor edx, edx
					mov r8d, 1000000000
					div r8
					mov [rsp + frame.req + sys.Timespec.tv_sec], rax
					mov [rsp + frame.req + sys.Timespec.tv_nsec], rdx
				end

				repeat
					a0 = sys.CLOCK_MONOTONIC
					a1 = 0
					addr_stack @a2, frame.req
					addr_stack @a3, frame.rem
					if_arch x86
						mov r10, @a3
					elseif_arch aarch64
					end
					sys_trap _SYS_CLOCK_NANOSLEEP
					t0 = -sys.EINTR
					if res == t0 then
						t1 = mem64[stack + frame.rem + sys.Timespec.tv_sec]
						mem64[stack + frame.req + sys.Timespec.tv_sec] = t1
						t1 = mem64[stack + frame.rem + sys.Timespec.tv_nsec]
						mem64[stack + frame.req + sys.Timespec.tv_nsec] = t1
					end
				until res ~= t0
			end
			ret
		end

	align 4
	// sleep_until_ns(deadline_monotonic_ns: u64) -> ret0=0 on success or -errno
	sleep_until_ns:
		do
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
			let t0 @ abi.t0, res @ abi.ret0

			frame locals(req: sys.Timespec), align 16
				if_arch aarch64
					movi x4, 1000000000
					udiv x5, x0, x4
					msub x6, x5, x4, x0
					str x5, [sp, frame.req + sys.Timespec.tv_sec]
					str x6, [sp, frame.req + sys.Timespec.tv_nsec]
				elseif_arch x86
					mov rax, rdi
					xor edx, edx
					mov r8d, 1000000000
					div r8
					mov [rsp + frame.req + sys.Timespec.tv_sec], rax
					mov [rsp + frame.req + sys.Timespec.tv_nsec], rdx
				end

				repeat
					a0 = sys.CLOCK_MONOTONIC
					a1 = _TIMER_ABSTIME
					addr_stack @a2, frame.req
					a3 = 0
					if_arch x86
						xor r10d, r10d
					elseif_arch aarch64
					end
					sys_trap _SYS_CLOCK_NANOSLEEP
					t0 = -sys.EINTR
				until res ~= t0
			end
			ret
		end

	end
elseif_abi darwin
	import "../abi/darwin.asm" as dar

	_DAR_SYS_SELECT       = 93
	_DAR_SYS_GETTIMEOFDAY = 116

	struct _DarTimeval, layout=c
		tv_sec:  i64
		tv_usec: i32
		_pad:    u32
	end
	assert _DarTimeval.SIZE == 16
	assert _DarTimeval.tv_sec == 0
	assert _DarTimeval.tv_usec == 8

	// hydro: function clock_monotonic_ns(): u64
	contract clock_monotonic_ns
		inputs    none
		outputs   abi.ret0
		clobbers  abi.arg1, abi.arg2, abi.arg3, abi.arg4, flags
		stack_max 0
		stack_net 0
	end

	// hydro: function clock_realtime_ns(): u64
	contract clock_realtime_ns
		inputs    none
		outputs   abi.ret0
		clobbers  abi.volatile_gp, abi.syscall_clobbers, flags
		stack_max 32
		stack_net 0
	end

	// hydro: function sleep_ns(duration_ns: u64): i64
	contract sleep_ns
		inputs    abi.arg0
		outputs   abi.ret0
		clobbers  abi.volatile_gp, abi.lr, abi.syscall_clobbers, flags
		stack_max 112
		stack_net 0
	end

	// hydro: function sleep_until_ns(deadline_monotonic_ns: u64): i64
	contract sleep_until_ns
		inputs    abi.arg0
		outputs   abi.ret0
		clobbers  abi.volatile_gp, abi.lr, abi.syscall_clobbers, flags
		stack_max 64
		stack_net 0
	end

	region text, align=16

	if_arch aarch64
		align 4
		// clock_monotonic_ns() -> x0=monotonic nanoseconds (zero-syscall EL0 cntvct_el0/cntfrq_el0)
		// Overflow-safe: sec = cnt / frq; rem = cnt % frq; ns = sec * 1_000_000_000 + (rem * 1_000_000_000) / frq.
		clock_monotonic_ns:
			isb
			mrs x0, cntvct_el0
			mrs x1, cntfrq_el0
			cbz x1, .cmn_zero
			udiv x2, x0, x1
			msub x3, x2, x1, x0
			movi x4, 1000000000
			mul x2, x2, x4
			mul x3, x3, x4
			udiv x3, x3, x1
			add x0, x2, x3
			ret
		.cmn_zero:
			mov x0, 0
			ret

			align 4
			// clock_realtime_ns() -> x0=UTC Unix epoch nanoseconds (or 0 on error)
		clock_realtime_ns:
			frame locals(tv: _DarTimeval), align 16
				str xzr, [sp, frame.tv + 0]
				str xzr, [sp, frame.tv + 8]
				add x0, sp, frame.tv
				mov x1, 0
				mov x2, 0
				mov x16, _DAR_SYS_GETTIMEOFDAY
				svc 0x80
				b.cs .drt_err
				cbnz x0, .drt_have
				ldr x0, [sp, frame.tv + _DarTimeval.tv_sec]
				ldr w1, [sp, frame.tv + _DarTimeval.tv_usec]
			.drt_have:
				mov w1, w1
				movi x2, 1000000000
				mul x0, x0, x2
				mov x3, 1000
				mul x1, x1, x3
				add x0, x0, x1
				b .drt_ret
			.drt_err:
				mov x0, 0
			.drt_ret:
			end
			ret

			align 4
			// sleep_until_ns(x0=deadline_monotonic_ns) -> x0=0 or -errno
		sleep_until_ns:
			frame save x29, x30, x19, locals(tv: _DarTimeval), align 16
				mov x19, x0
			.dsu_lp:
				bl clock_monotonic_ns
				cmp x0, x19
				b.hs .dsu_ok
				sub x1, x19, x0
				movi x2, 1000000000
				udiv x3, x1, x2                 // sec
				msub x4, x3, x2, x1             // rem_ns
				add x4, x4, 999
				mov x5, 1000
				udiv x4, x4, x5                 // usec
				movi x5, 1000000
				cmp x4, x5
				b.lo .dsu_st
				add x3, x3, 1
				sub x4, x4, x5
			.dsu_st:
				str x3, [sp, frame.tv + _DarTimeval.tv_sec]
				str w4, [sp, frame.tv + _DarTimeval.tv_usec]
				str wzr, [sp, frame.tv + 12]
				mov x0, 0
				mov x1, 0
				mov x2, 0
				mov x3, 0
				add x4, sp, frame.tv
				mov x16, _DAR_SYS_SELECT
				svc 0x80
				b.cc .dsu_ok
				cmp x0, dar.EINTR
				b.eq .dsu_lp
				neg x0, x0
				b .dsu_ret
			.dsu_ok:
				mov x0, 0
			.dsu_ret:
			end
			ret

			align 4
			// sleep_ns(x0=duration_ns) -> x0=0 or -errno
		sleep_ns:
			cbz x0, .dsn_zero
			frame save x29, x30, x19, align 16
				mov x19, x0
				bl clock_monotonic_ns
				adds x0, x0, x19
				b.cc .dsn_go
				mov x0, -1
			.dsn_go:
				bl sleep_until_ns
			end
			ret
		.dsn_zero:
			mov x0, 0
			ret

		elseif_arch x86_64
			align 16
			// clock_monotonic_ns() -> rax=monotonic nanoseconds via XNU commpage TSC timebase
			// _COMM_PAGE_TIME_DATA_START = 0x00007fffffe00050:
			//   +0x00 _NT_TSC_BASE (u64), +0x08 _NT_SCALE (u32), +0x0c _NT_SHIFT (u32),
			//   +0x10 _NT_NS_BASE (u64), +0x18 _NT_GENERATION (u32).
		clock_monotonic_ns:
			mov r8, 0x00007fffffe00050
		.cmn_retry:
			mov esi, [r8 + 0x18]            // gen = _NT_GENERATION
			test esi, esi
			jz .cmn_retry
			lfence
			rdtsc
			shl rdx, 32
			or rax, rdx                     // tsc
			sub rax, [r8 + 0x00]            // delta = tsc - _NT_TSC_BASE
			mov ecx, [r8 + 0x0c]            // _NT_SHIFT
			and ecx, 0x1f
			shl rax, cl                     // delta <<= (_NT_SHIFT & 0x1f)
			mov edx, [r8 + 0x08]            // _NT_SCALE (zero-extended u32)
			mul rdx                         // rdx:rax = delta * _NT_SCALE
			shrd rax, rdx, 32               // (lo >> 32) | (hi << 32)
			add rax, [r8 + 0x10]            // + _NT_NS_BASE
			cmp [r8 + 0x18], esi
			jne .cmn_retry
			ret

			align 16
			// clock_realtime_ns() -> rax=UTC Unix epoch nanoseconds (or 0 on error)
		clock_realtime_ns:
			frame locals(tv: _DarTimeval), align 16
				mov qword [rsp + frame.tv + 0], 0
				mov qword [rsp + frame.tv + 8], 0
				lea rdi, [rsp + frame.tv]
				xor esi, esi
				xor edx, edx
				mov eax, 0x2000000 | _DAR_SYS_GETTIMEOFDAY
				syscall
				jc .drt_err
				test rax, rax
				jnz .drt_have
				mov rax, [rsp + frame.tv + _DarTimeval.tv_sec]
				mov edx, [rsp + frame.tv + _DarTimeval.tv_usec]
			.drt_have:
				mov edx, edx
				imul rax, rax, 1000000000
				imul rdx, rdx, 1000
				add rax, rdx
				jmp .drt_ret
			.drt_err:
				xor eax, eax
			.drt_ret:
			end
			ret

			align 16
			// sleep_until_ns(rdi=deadline_monotonic_ns) -> rax=0 or -errno
		sleep_until_ns:
			frame save rbx, locals(tv: _DarTimeval), align 16
				mov rbx, rdi
			.dsu_lp:
				call clock_monotonic_ns
				cmp rax, rbx
				jae .dsu_ok
				mov rcx, rbx
				sub rcx, rax                    // rem_ns
				mov rax, rcx
				xor edx, edx
				mov r8d, 1000000000
				div r8                          // rax=sec, rdx=rem_ns
				mov r9, rax                     // sec
				lea rax, [rdx + 999]
				xor edx, edx
				mov r8d, 1000
				div r8                          // rax=usec
				cmp rax, 1000000
				jb .dsu_st
				add r9, 1
				sub rax, 1000000
			.dsu_st:
				mov [rsp + frame.tv + _DarTimeval.tv_sec], r9
				mov [rsp + frame.tv + _DarTimeval.tv_usec], eax
				mov dword [rsp + frame.tv + 12], 0
				xor edi, edi
				xor esi, esi
				xor edx, edx
				xor r10d, r10d
				lea r8, [rsp + frame.tv]
				mov eax, 0x2000000 | _DAR_SYS_SELECT
				syscall
				jnc .dsu_ok
				cmp rax, dar.EINTR
				je .dsu_lp
				neg rax
				jmp .dsu_ret
			.dsu_ok:
				xor eax, eax
			.dsu_ret:
			end
			ret

			align 16
			// sleep_ns(rdi=duration_ns) -> rax=0 or -errno
		sleep_ns:
			test rdi, rdi
			jz .dsn_zero
			frame save rbx, align 16
				mov rbx, rdi
				call clock_monotonic_ns
				add rax, rbx
				jnc .dsn_go
				mov rax, -1
			.dsn_go:
				mov rdi, rax
				call sleep_until_ns
			end
			ret
		.dsn_zero:
			xor eax, eax
			ret

		else
			assert 0
	end
	end
elseif_abi win64
	_WIN_EPOCH_100NS                       = 116444736000000000
	_CREATE_WAITABLE_TIMER_HIGH_RESOLUTION = 2
	_TIMER_ALL_ACCESS                      = 0x1F0003
	_WIN_INFINITE                          = 0xFFFFFFFF

	contract iat_QueryPerformanceCounter
		callback
			inputs    abi.arg0
			outputs   abi.ret0
			clobbers  abi.volatile, flags
			stack_max 0
			stack_net 0
		end

		contract iat_QueryPerformanceFrequency
			callback
				inputs    abi.arg0
				outputs   abi.ret0
				clobbers  abi.volatile, flags
				stack_max 0
				stack_net 0
			end

			contract iat_GetSystemTimePreciseAsFileTime
				callback
					inputs    abi.arg0
					outputs   none
					clobbers  abi.volatile, flags
					stack_max 0
					stack_net 0
				end

				contract iat_CreateWaitableTimerExW
					callback
						inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
						outputs   abi.ret0
						clobbers  abi.volatile, flags
						stack_max 0
						stack_net 0
					end

					contract iat_CreateWaitableTimerA
						callback
							inputs    abi.arg0, abi.arg1, abi.arg2
							outputs   abi.ret0
							clobbers  abi.volatile, flags
							stack_max 0
							stack_net 0
						end

						contract iat_SetWaitableTimer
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

									contract iat_Sleep
										callback
											inputs    abi.arg0
											outputs   none
											clobbers  abi.volatile, flags
											stack_max 0
											stack_net 0
										end

										// hydro: function clock_monotonic_ns(): u64
										contract clock_monotonic_ns
											inputs    none
											outputs   abi.ret0
											clobbers  abi.volatile, abi.lr, flags
											stack_max 64
											stack_net 0
										end

										// hydro: function clock_realtime_ns(): u64
										contract clock_realtime_ns
											inputs    none
											outputs   abi.ret0
											clobbers  abi.volatile, abi.lr, flags
											stack_max 64
											stack_net 0
										end

										// hydro: function sleep_ns(duration_ns: u64): i64
										contract sleep_ns
											inputs    abi.arg0
											outputs   abi.ret0
											clobbers  abi.volatile, abi.lr, flags
											stack_max 96
											stack_net 0
										end

										// hydro: function sleep_until_ns(deadline_monotonic_ns: u64): i64
										contract sleep_until_ns
											inputs    abi.arg0
											outputs   abi.ret0
											clobbers  abi.volatile, abi.lr, flags
											stack_max 160
											stack_net 0
										end

										region text, align=16

										if_arch aarch64
											align 4
											// clock_monotonic_ns() -> x0=monotonic nanoseconds (overflow-safe QPC/QPF, 0 if frq==0)
											clock_monotonic_ns:
												frame save x29, x30, locals(cnt: u64, frq: u64), align 16
													add x0, sp, frame.cnt
													call [iat_QueryPerformanceCounter] using x8
													add x0, sp, frame.frq
													call [iat_QueryPerformanceFrequency] using x8
													ldr x1, [sp, frame.cnt]
													ldr x3, [sp, frame.frq]
													cbz x3, .cmn_z
													udiv x4, x1, x3
													msub x5, x4, x3, x1
													movi x6, 1000000000
													mul x4, x4, x6
													mul x5, x5, x6
													udiv x5, x5, x3
													add x0, x4, x5
													b .cmn_ret
												.cmn_z:
													mov x0, 0
												.cmn_ret:
												end
												ret

												align 4
												// clock_realtime_ns() -> x0=UTC Unix epoch nanoseconds
											clock_realtime_ns:
												frame save x29, x30, locals(ft: u64), align 16
													add x0, sp, frame.ft
													call [iat_GetSystemTimePreciseAsFileTime] using x8
													ldr x0, [sp, frame.ft]
													movi x1, _WIN_EPOCH_100NS
													cmp x0, x1
													b.ls .wrt_z
													sub x0, x0, x1
													mov x2, 100
													mul x0, x0, x2
													b .wrt_ret
												.wrt_z:
													mov x0, 0
												.wrt_ret:
												end
												ret

												align 4
												// sleep_ns(x0=duration_ns) -> x0=0
											sleep_ns:
												cbz x0, .wsn_zero
												frame save x29, x30, x19, x20, locals(due: i64), align 16
													mov x19, x0
													// ticks = ceil(duration_ns / 100)
													mov x1, 100
													udiv x2, x19, x1
													msub x3, x2, x1, x19
													cbz x3, .wsn_t_ok
													add x2, x2, 1
												.wsn_t_ok:
													neg x2, x2
													str x2, [sp, frame.due]

													mov x0, 0
													mov x1, 0
													mov x2, _CREATE_WAITABLE_TIMER_HIGH_RESOLUTION
													movi x3, _TIMER_ALL_ACCESS
													call [iat_CreateWaitableTimerExW] using x8
													cbnz x0, .wsn_have_tmr

													mov x0, 0
													mov x1, 1
													mov x2, 0
													call [iat_CreateWaitableTimerA] using x8
													cbnz x0, .wsn_have_tmr

													// Fallback: Sleep(ceil(duration_ns / 1_000_000))
													movi x1, 1000000
													udiv x0, x19, x1
													msub x2, x0, x1, x19
													cbz x2, .wsn_ms_ok
													add x0, x0, 1
												.wsn_ms_ok:
													movi x3, 0xFFFFFFFE
													cmp x0, x3
													b.ls .wsn_slp
													mov x0, x3
												.wsn_slp:
													call [iat_Sleep] using x8
													mov x0, 0
													b .wsn_ret

												.wsn_have_tmr:
													mov x20, x0
													add x1, sp, frame.due
													mov x2, 0
													mov x3, 0
													mov x4, 0
													mov x5, 0
													call [iat_SetWaitableTimer] using x8
													cbz w0, .wsn_close
													mov x0, x20
													movi x1, _WIN_INFINITE
													call [iat_WaitForSingleObject] using x8
												.wsn_close:
													mov x0, x20
													call [iat_CloseHandle] using x8
													mov x0, 0
												.wsn_ret:
												end
												ret
											.wsn_zero:
												mov x0, 0
												ret

												align 4
												// sleep_until_ns(x0=deadline_monotonic_ns) -> x0=0
											sleep_until_ns:
												frame save x29, x30, x19, align 16
													mov x19, x0
													bl clock_monotonic_ns
													cmp x0, x19
													b.hs .wsu_ok
													sub x0, x19, x0
													bl sleep_ns
													b .wsu_ret
												.wsu_ok:
													mov x0, 0
												.wsu_ret:
												end
												ret

											elseif_arch x86_64
												align 16
												// clock_monotonic_ns() -> rax=monotonic nanoseconds (overflow-safe QPC/QPF, 0 if frq==0)
											clock_monotonic_ns:
												frame outargs 32, locals(cnt: u64, frq: u64), align 16
													lea rcx, [rsp + frame.cnt]
													call [iat_QueryPerformanceCounter] // advise:contract iat_QueryPerformanceCounter
													lea rcx, [rsp + frame.frq]
													call [iat_QueryPerformanceFrequency] // advise:contract iat_QueryPerformanceFrequency
													mov rax, [rsp + frame.cnt]
													mov r8, [rsp + frame.frq]
													test r8, r8
													jz .cmn_z
													xor edx, edx
													div r8
													mov r9d, 1000000000
													imul rcx, rax, 1000000000
													mov rax, rdx
													mul r9
													div r8
													add rax, rcx
													jmp .cmn_ret
												.cmn_z:
													xor eax, eax
												.cmn_ret:
												end
												ret

												align 16
												// clock_realtime_ns() -> rax=UTC Unix epoch nanoseconds
											clock_realtime_ns:
												frame outargs 32, locals(ft: u64), align 16
													lea rcx, [rsp + frame.ft]
													call [iat_GetSystemTimePreciseAsFileTime] // advise:contract iat_GetSystemTimePreciseAsFileTime
													mov rax, [rsp + frame.ft]
													mov r8, _WIN_EPOCH_100NS
													cmp rax, r8
													jbe .wrt_z
													sub rax, r8
													imul rax, rax, 100
													jmp .wrt_ret
												.wrt_z:
													xor eax, eax
												.wrt_ret:
												end
												ret

												align 16
												// sleep_ns(rcx=duration_ns) -> rax=0
											sleep_ns:
												test rcx, rcx
												jz .wsn_zero
												frame save rbx, r12, outargs 48, locals(due: i64), align 16
													mov rbx, rcx
													// ticks = ceil(duration_ns / 100)
													mov rax, rbx
													xor edx, edx
													mov r8d, 100
													div r8
													test rdx, rdx
													jz .wsn_t_ok
													add rax, 1
												.wsn_t_ok:
													neg rax
													mov [rsp + frame.due], rax

													xor ecx, ecx
													xor edx, edx
													mov r8d, _CREATE_WAITABLE_TIMER_HIGH_RESOLUTION
													mov r9d, _TIMER_ALL_ACCESS
													call [iat_CreateWaitableTimerExW] // advise:contract iat_CreateWaitableTimerExW
													test rax, rax
													jnz .wsn_have_tmr

													xor ecx, ecx
													mov edx, 1
													xor r8d, r8d
													call [iat_CreateWaitableTimerA] // advise:contract iat_CreateWaitableTimerA
													test rax, rax
													jnz .wsn_have_tmr

													// Fallback: Sleep(ceil(duration_ns / 1_000_000))
													mov rax, rbx
													xor edx, edx
													mov r8d, 1000000
													div r8
													test rdx, rdx
													jz .wsn_ms_ok
													add rax, 1
												.wsn_ms_ok:
													mov r8d, 0xFFFFFFFE
													cmp rax, r8
													jbe .wsn_slp
													mov rax, r8
												.wsn_slp:
													mov rcx, rax
													call [iat_Sleep] // advise:contract iat_Sleep
													xor eax, eax
													jmp .wsn_ret

												.wsn_have_tmr:
													mov r12, rax
													mov rcx, r12
													lea rdx, [rsp + frame.due]
													xor r8d, r8d
													xor r9d, r9d
													mov qword [rsp + 32], 0
													mov qword [rsp + 40], 0
													call [iat_SetWaitableTimer] // advise:contract iat_SetWaitableTimer
													test eax, eax
													jz .wsn_close
													mov rcx, r12
													mov edx, _WIN_INFINITE
													call [iat_WaitForSingleObject] // advise:contract iat_WaitForSingleObject
												.wsn_close:
													mov rcx, r12
													call [iat_CloseHandle] // advise:contract iat_CloseHandle
													xor eax, eax
												.wsn_ret:
												end
												ret
											.wsn_zero:
												xor eax, eax
												ret

												align 16
												// sleep_until_ns(rcx=deadline_monotonic_ns) -> rax=0
											sleep_until_ns:
												frame save rbx, outargs 32, align 16
													mov rbx, rcx
													call clock_monotonic_ns
													cmp rax, rbx
													jae .wsu_ok
													mov rcx, rbx
													sub rcx, rax
													call sleep_ns
													jmp .wsu_ret
												.wsu_ok:
													xor eax, eax
												.wsu_ret:
												end
												ret

											else
												assert 0
										end

										end

										dll_import k32, "KERNEL32.dll"
											QueryPerformanceCounter
											QueryPerformanceFrequency
											GetSystemTimePreciseAsFileTime
											CreateWaitableTimerExW
											CreateWaitableTimerA
											SetWaitableTimer
											WaitForSingleObject
											CloseHandle
											Sleep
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
									end
