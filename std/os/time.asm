// std/os/time.asm — Layer 2: Unified Cross-OS Zero-Byte Monotonic Clock Façade
// Targets: `sysv_x64`, `aapcs64`, `darwin_a64`, `win64_x64`, `win64_a64`.
// Dispatches to:
//   - Linux  (`sysv_x64`, `aapcs64`)    -> SYS_CLOCK_GETTIME(CLOCK_MONOTONIC)
//   - macOS  (`darwin_a64`)             -> std/os/darwin.asm (EL0 isb + cntvct_el0 / cntfrq_el0)
//   - Win64  (`win64_x64`, `win64_a64`) -> KERNEL32.dll QueryPerformanceCounter / QueryPerformanceFrequency
// Emits 0 bytes on import. Caller emits `text` (and `iat`/`idt`/`rdata` on win64).
//
// Common Cross-OS Routine (identical 0-argument signature across all 5 targets):
//   clock_monotonic_ns() -> u64 nanoseconds

module_version 1, 0, 0

if_abi linux
	import "../abi/linux.asm" as sys

	// hydro: function clock_monotonic_ns(): u64
	contract clock_monotonic_ns
		inputs    none
		outputs   abi.ret0
		clobbers  abi.arg0, abi.arg1, abi.t0, abi.t1, abi.syscall_clobbers, flags
		stack_max 32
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

	end
elseif_abi darwin
	import "darwin.asm" as impl

	alias clock_monotonic_ns = impl.clock_monotonic_ns

	region text, align=16
		emit impl.text
	end
elseif_abi win64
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

			// hydro: function clock_monotonic_ns(): u64
			contract clock_monotonic_ns
				inputs    none
				outputs   abi.ret0
				clobbers  abi.volatile, abi.lr, flags
				stack_max 64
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
				else
					assert 0
			end

			end

			dll_import k32, "KERNEL32.dll"
				QueryPerformanceCounter
				QueryPerformanceFrequency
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
