// std/ffi.asm — Layer 0 (Silicon): 6-ABI Generic C FFI Call Trampoline
// Targets: `aapcs64`, `darwin_a64`, `win64_a64`, `sysv_x64`, `darwin_x64`, `win64_x64`.
// Dependencies: none (zero OS deps, zero globals, 0 bytes emitted on import).
//
// Provides `call_c(fn_ptr: u64, gp_args: *const u64, fp_args: *const u64, out_fp: *u64): u64`
//   - Passes up to 6 integer/pointer arguments (gp_args[0..5], or NULL for 0 args)
//   - Passes up to 4 IEEE-754 f64 arguments (fp_args[0..3], or NULL for 0 FP args)
//   - Returns GP ret0 (rax/x0) and writes FP ret0 (xmm0/d0) to *out_fp if non-NULL.
//
// hydro: function call_c(fn_ptr: u64, gp_args: *const u64, fp_args: *const u64, out_fp: *u64): u64

module_version 1, 0, 0

if_arch aarch64
	contract _ffi_target
		callback
			inputs    none
			outputs   abi.ret0
			clobbers  abi.volatile_gp, v0..v7, v16..v31, flags
			stack_net 0
		end
		// hydro: function call_c(fn_ptr: u64, gp_args: *const u64, fp_args: *const u64, out_fp: *u64): u64
		contract call_c
			inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
			outputs   abi.ret0
			clobbers  abi.volatile_gp, v0..v7, v16..v31, flags
			stack_net 0
		end
	elseif_abi win64_x64
		contract _ffi_target
			callback
				inputs    none
				outputs   abi.ret0
				clobbers  abi.volatile_gp, xmm0..xmm5, flags
				stack_net 0
			end
			// hydro: function call_c(fn_ptr: u64, gp_args: *const u64, fp_args: *const u64, out_fp: *u64): u64
			contract call_c
				inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
				outputs   abi.ret0
				clobbers  abi.volatile_gp, xmm0..xmm5, flags
				stack_net 0
			end
		else
			contract _ffi_target
				callback
					inputs    none
					outputs   abi.ret0
					clobbers  abi.volatile_gp, xmm0..xmm15, flags
					stack_net 0
				end
				// hydro: function call_c(fn_ptr: u64, gp_args: *const u64, fp_args: *const u64, out_fp: *u64): u64
				contract call_c
					inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
					outputs   abi.ret0
					clobbers  abi.volatile_gp, xmm0..xmm15, flags
					stack_net 0
				end
			end

			region text, align=16

			align 4
			call_c:
				if_arch aarch64
					stp x29, x30, [sp, #-32]!
					mov x29, sp
					stp x19, x20, [sp, #16]
					mov x19, x0
					mov x20, x3
					mov x9, x1
					mov x10, x2
					cbz x10, .no_fp_a64
					ldr d0, [x10, #0]
					ldr d1, [x10, #8]
					ldr d2, [x10, #16]
					ldr d3, [x10, #24]
				.no_fp_a64:
					cbz x9, .no_gp_a64
					ldr x0, [x9, #0]
					ldr x1, [x9, #8]
					ldr x2, [x9, #16]
					ldr x3, [x9, #24]
					ldr x4, [x9, #32]
					ldr x5, [x9, #40]
				.no_gp_a64:
					blr x19 // advise:contract _ffi_target
					cbz x20, .done_a64
					str d0, [x20, #0]
				.done_a64:
					ldp x19, x20, [sp, #16]
					ldp x29, x30, [sp], #32
					ret
				elseif_abi win64_x64
					push rbx
					push r12
					push rbp
					sub rsp, 48
					mov rbx, rcx
					mov r10, rdx
					mov r11, r8
					mov r12, r9
					test r11, r11
					jz .no_fp_w64
					movsd xmm0, [r11 + 0]
					movsd xmm1, [r11 + 8]
					movsd xmm2, [r11 + 16]
					movsd xmm3, [r11 + 24]
				.no_fp_w64:
					test r10, r10
					jz .no_gp_w64
					mov rcx, [r10 + 0]
					mov rdx, [r10 + 8]
					mov r8,  [r10 + 16]
					mov r9,  [r10 + 24]
					mov rax, [r10 + 32]
					mov [rsp + 32], rax
					mov rax, [r10 + 40]
					mov [rsp + 40], rax
				.no_gp_w64:
					call rbx // advise:contract _ffi_target
					test r12, r12
					jz .done_w64
					movsd [r12], xmm0
				.done_w64:
					add rsp, 48
					pop rbp
					pop r12
					pop rbx
					ret
				elseif_arch x86
					push rbx
					push r12
					push rbp
					mov rbx, rdi
					mov r10, rsi
					mov r11, rdx
					mov r12, rcx
					xor eax, eax
					test r11, r11
					jz .no_fp_x64
					movsd xmm0, [r11 + 0]
					movsd xmm1, [r11 + 8]
					movsd xmm2, [r11 + 16]
					movsd xmm3, [r11 + 24]
					mov eax, 4
				.no_fp_x64:
					test r10, r10
					jz .no_gp_x64
					mov rdi, [r10 + 0]
					mov rsi, [r10 + 8]
					mov rdx, [r10 + 16]
					mov rcx, [r10 + 24]
					mov r8,  [r10 + 32]
					mov r9,  [r10 + 40]
				.no_gp_x64:
					call rbx // advise:contract _ffi_target
					test r12, r12
					jz .done_x64
					movsd [r12], xmm0
				.done_x64:
					pop rbp
					pop r12
					pop rbx
					ret
				end

			end
