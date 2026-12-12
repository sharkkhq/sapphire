// std/crypto/random_darwin.asm — Layer 2: macOS CSPRNG (XNU SYS_GETENTROPY = 500)
// Targets: `darwin_a64` (ARM64) & `darwin_x64` (x86-64).
// Dependencies: Layer 0 (std/abi/darwin.asm)
// Emits 0 bytes on import. Zero hidden mutable globals.
// Matches std/crypto/random_linux.asm symbol surface (fill_bytes, u64).
// Automatically chunks requests > 256 bytes to honor XNU getentropy(2)'s 256-byte limit.

module_version 1, 0, 0

import "../abi/darwin.asm" as dar

if_abi darwin

	// hydro: function fill_bytes(dst: *u8, len: usize): isize
	contract fill_bytes
		inputs    abi.arg0, abi.arg1
		outputs   abi.ret0
		clobbers  abi.arg0, abi.arg1, abi.arg2, abi.t0, abi.syscall_clobbers, flags
		stack_max 32
		stack_net 0
	end

	// hydro: function u64(): (u64, bool)
	contract u64
		inputs    none
		outputs   abi.ret0, abi.ret1
		clobbers  abi.arg0, abi.arg1, abi.arg2, abi.t0, abi.lr, abi.syscall_clobbers, flags
		stack_max 64
		stack_net 0
	end

	region text, align=16

	if_arch aarch64

		// fill_bytes(x0=dst, x1=len) -> x0=0 on success, -errno on failure
		align 4
		fill_bytes:
			frame save x19, x20, align 16
				mov x19, x0                     // cur dst
				mov x20, x1                     // rem bytes
			.rf_lp:
				cbz x20, .rf_ok
				mov x2, 256
				cmp x20, x2
				csel x1, x20, x2, lo            // chunk = min(rem, 256)
				mov x9, x1                      // save chunk size
				mov x0, x19
				mov x16, dar.SYS_GETENTROPY
				svc 0x80
				b.cs .rf_err
				add x19, x19, x9
				sub x20, x20, x9
				b .rf_lp
			.rf_ok:
				mov x0, 0
				b .rf_done
			.rf_err:
				neg x0, x0                      // normalize Darwin positive errno -> -errno
			.rf_done:
			end
			ret

			// u64() -> (x0=val, x1=1) on success, (x0=0, x1=0) on failure
			align 4
		u64:
			frame save x29, x30, locals(buf: u64), align 16
				add x0, sp, frame.buf
				mov x1, 8
				bl fill_bytes
				cbnz x0, .ru_fail
				ldr x0, [sp, frame.buf]
				mov x1, 1
				b .ru_done
			.ru_fail:
				mov x0, 0
				mov x1, 0
			.ru_done:
			end
			ret

		elseif_arch x86_64

			// fill_bytes(rdi=dst, rsi=len) -> rax=0 on success, -errno on failure
			align 16
		fill_bytes:
			frame save rbx, r12, r13, align 16
				mov rbx, rdi                    // cur dst
				mov r12, rsi                    // rem bytes
			.rf_lp:
				test r12, r12
				jz .rf_ok
				mov r13d, 256
				cmp r12, r13
				cmovb r13, r12                  // chunk = min(rem, 256)
				mov rdi, rbx
				mov rsi, r13
				mov eax, 0x2000000 | dar.SYS_GETENTROPY
				syscall
				jc .rf_err
				add rbx, r13
				sub r12, r13
				jmp .rf_lp
			.rf_ok:
				xor eax, eax
				jmp .rf_done
			.rf_err:
				neg rax                         // normalize Darwin positive errno -> -errno
			.rf_done:
			end
			ret

			// u64() -> (rax=val, rdx=1) on success, (rax=0, rdx=0) on failure
			align 16
		u64:
			frame locals(buf: u64), align 16
				lea rdi, [rsp + frame.buf]
				mov esi, 8
				call fill_bytes
				test rax, rax
				jnz .ru_fail
				mov rax, [rsp + frame.buf]
				mov edx, 1
				jmp .ru_done
			.ru_fail:
				xor eax, eax
				xor edx, edx
			.ru_done:
			end
			ret

		else
			assert 0
	end

	end

end
