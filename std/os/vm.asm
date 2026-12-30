// std/os/vm.asm — Layer 2: Unified Cross-OS Virtual Memory Façade
// Targets: `sysv_x64`, `aapcs64`, `darwin_a64`, `darwin_x64`, `win64_x64`, `win64_a64`.
// Dependencies: Layer 0 (`std/abi/linux.asm`, `std/abi/darwin.asm`, or `std/abi/win32.asm`).
// Emits 0 bytes on import. Pin-safe (never touches `abi.s5`/`r15`/`x28`).
// Caller emits `vm.text` (and `vm.iat`/`vm.idt`/`vm.rdata` on Win64).
// Flat Win64 checks can emit `vm.flat_imports` instead of placing PE sections.
//
// Uniform Public API:
//   alloc_rw(size: usize) -> *u8
//     Allocates page-aligned zeroed RW anonymous memory; returns 0 on failure or size == 0.
//   free(ptr: *u8, size: usize) -> i64
//     Releases memory; returns 0 on success, < 0 on error.
//   protect(ptr: *u8, size: usize, prot: u32) -> i64
//     Updates page protections (PROT_* bitmask); returns 0 on success, < 0 on error.
//   remap(ptr: *u8, old_size: usize, new_size: usize) -> *u8
//     Resizes an RW mapping (kernel mremap(MREMAP_MAYMOVE) on Linux; deterministic
//     alloc_rw + copy min(old_size, new_size) + free fallback on Darwin & Win64).
//     Returns new pointer on success, or 0 on failure / zero size / null ptr.
//   region text_jit (optional W^X JIT helpers; caller emits `vm.text` + `vm.text_jit`):
//     jit_alloc(size: usize) -> *u8
//     jit_write_begin(ptr: *u8, size: usize, jit_procs: *const JitProcs) -> i64
//     jit_seal(ptr: *u8, size: usize, jit_procs: *const JitProcs) -> i64
//     jit_free(ptr: *u8, size: usize) -> i64
//     jit_mirror_alloc(size: usize) -> (*u8, *u8)
//     jit_mirror_flush(rw: *u8, rx: *u8, size: usize)
//     jit_mirror_free(rw: *u8, rx: *u8, size: usize) -> i64

module_version 1, 0, 0

// Optional memory observations: emit vm.text_headroom. See vm.hydro for
// sources, status values, and the distinction between estimates and budgets.
import "vm_headroom.hydro" as memory
alias Observation = memory.Observation
alias Headroom = memory.Headroom
alias headroom = memory.headroom
alias headroom_at = memory.headroom_at
alias headroom_with_host = memory.headroom_with_host
UNKNOWN = 0
OBSERVED = 1
UNSUPPORTED = 2
UNLIMITED = 3
region text_headroom, align=16
	emit memory.text
	emit memory.rodata
end

// ---- Portable Page Protection Flags ----
PROT_NONE  = 0
PROT_READ  = 1
PROT_WRITE = 2
PROT_EXEC  = 4

// ---- Optional Darwin libSystem W^X JIT Function Table (16 bytes; 0/null on Linux & Win64) ----
// Matches `std/macho64_exe.asm`'s `got_jit` layout 1-to-1.
struct JitProcs, layout=c
	pthread_jit_write_protect_np: u64 // +0  void (*)(int enabled)
	sys_icache_invalidate:        u64 // +8  void (*)(void *start, usize len)
end
assert JitProcs.SIZE == 16

if_abi linux
	import "../abi/linux.asm" as sys

	assert PROT_NONE  == sys.PROT_NONE
	assert PROT_READ  == sys.PROT_READ
	assert PROT_WRITE == sys.PROT_WRITE
	assert PROT_EXEC  == sys.PROT_EXEC

	// ---- Contracts ----

	// hydro: function alloc_rw(size: usize): *u8
	contract alloc_rw
		inputs    abi.arg0
		outputs   abi.ret0
		clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.syscall_clobbers, flags
		stack_max 0
		stack_net 0
	end

	// hydro: function free(ptr: *u8, size: usize): i64
	contract free
		inputs    abi.arg0, abi.arg1
		outputs   abi.ret0
		clobbers  abi.syscall_clobbers, flags
		stack_max 0
		stack_net 0
	end

	// hydro: function protect(ptr: *u8, size: usize, prot: u32): i64
	contract protect
		inputs    abi.arg0, abi.arg1, abi.arg2
		outputs   abi.ret0
		clobbers  abi.syscall_clobbers, flags
		stack_max 0
		stack_net 0
	end

	// hydro: function remap(ptr: *u8, old_size: usize, new_size: usize): *u8
	contract remap
		inputs    abi.arg0, abi.arg1, abi.arg2
		outputs   abi.ret0
		clobbers  abi.arg3, abi.arg4, abi.t0, abi.syscall_clobbers, flags
		stack_max 0
		stack_net 0
	end

	// hydro: function mmap_raw(req_buf: *const u64): i64
	contract mmap_raw
		inputs    abi.arg0
		outputs   abi.ret0
		clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.syscall_clobbers, flags
		stack_max 0
		stack_net 0
	end

	// hydro: function munmap_raw(addr: u64, length: u64): i64
	contract munmap_raw
		inputs    abi.arg0, abi.arg1
		outputs   abi.ret0
		clobbers  abi.syscall_clobbers, flags
		stack_max 0
		stack_net 0
	end

	// hydro: function jit_alloc(size: usize): *u8
	contract jit_alloc
		inputs    abi.arg0
		outputs   abi.ret0
		clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.syscall_clobbers, flags
		stack_max 0
		stack_net 0
	end

	// hydro: function jit_write_begin(ptr: *u8, size: usize, jit_procs: *const JitProcs): i64
	contract jit_write_begin
		inputs    abi.arg0, abi.arg1, abi.arg2
		outputs   abi.ret0
		clobbers  abi.arg1, abi.arg2, abi.t0, abi.syscall_clobbers, flags
		stack_max 0
		stack_net 0
	end

	// hydro: function jit_seal(ptr: *u8, size: usize, jit_procs: *const JitProcs): i64
	contract jit_seal
		inputs    abi.arg0, abi.arg1, abi.arg2
		outputs   abi.ret0
		clobbers  abi.volatile_gp, abi.lr, flags
		stack_max 48
		stack_net 0
	end

	// hydro: function jit_free(ptr: *u8, size: usize): i64
	contract jit_free
		inputs    abi.arg0, abi.arg1
		outputs   abi.ret0
		clobbers  abi.arg1, abi.t0, abi.syscall_clobbers, flags
		stack_max 0
		stack_net 0
	end

	// hydro: function jit_mirror_alloc(size: usize): (*u8, *u8)
	contract jit_mirror_alloc
		inputs    abi.arg0
		outputs   abi.ret0, abi.ret1
		clobbers  abi.volatile_gp, abi.syscall_clobbers, flags
		stack_max 96
		stack_net 0
	end

	// hydro: function jit_mirror_flush(rw: *u8, rx: *u8, size: usize)
	contract jit_mirror_flush
		inputs    abi.arg0, abi.arg1, abi.arg2
		clobbers  abi.volatile_gp, flags
		stack_max 0
		stack_net 0
	end

	// hydro: function jit_mirror_free(rw: *u8, rx: *u8, size: usize): i64
	contract jit_mirror_free
		inputs    abi.arg0, abi.arg1, abi.arg2
		outputs   abi.ret0
		clobbers  abi.volatile_gp, abi.syscall_clobbers, flags
		stack_max 64
		stack_net 0
	end

	region text, align=16

	alloc_rw:
		do
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
			let a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
			let t0 @ abi.t0, res @ abi.ret0

			if a0 == 0 then
				res = 0
				ret
			end

			a1 = a0
			a0 = 0
			a2 = sys.PROT_READ | sys.PROT_WRITE
			a4 = -1
			a5 = 0
			if_arch x86
				mov r10d, sys.MAP_PRIVATE | sys.MAP_ANONYMOUS
			elseif_arch aarch64
				mov @a3, sys.MAP_PRIVATE | sys.MAP_ANONYMOUS
			end
			sys_trap sys.SYS_MMAP
			movi @t0, -4095
			if res >=u t0 then
				res = 0
			end
			ret
		end

	free:
		do
			sys_trap sys.SYS_MUNMAP
			ret
		end

	protect:
		do
			sys_trap sys.SYS_MPROTECT
			ret
		end

	remap:
		do
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
			let a3 @ abi.arg3, a4 @ abi.arg4
			let t0 @ abi.t0, res @ abi.ret0

			if a0 == 0 then
				res = 0
				ret
			end
			if a1 == 0 then
				res = 0
				ret
			end
			if a2 == 0 then
				res = 0
				ret
			end

			if_arch x86
				mov r10d, sys.MREMAP_MAYMOVE
				xor r8d, r8d
			elseif_arch aarch64
				mov @a3, sys.MREMAP_MAYMOVE
				mov @a4, 0
			end
			sys_trap sys.SYS_MREMAP
			movi @t0, -4095
			if res >=u t0 then
				res = 0
			end
			ret
		end

	mmap_raw:
		do
			if_arch aarch64
				mov x9, x0
				mov x0, 0
				ldr x1, [x9, 0]
				ldr x2, [x9, 8]
				ldr x3, [x9, 16]
				ldr x4, [x9, 24]
				ldr x5, [x9, 32]
				sys_trap sys.SYS_MMAP
			elseif_arch x86
				mov rsi, qword [rdi + 0]
				mov rdx, qword [rdi + 8]
				mov r10, qword [rdi + 16]
				mov r8, qword [rdi + 24]
				mov r9, qword [rdi + 32]
				xor edi, edi
				sys_trap sys.SYS_MMAP
			end
			ret
		end

	munmap_raw:
		do
			sys_trap sys.SYS_MUNMAP
			ret
		end

	end

	region text_jit, exec, align=16

	jit_alloc:
		do
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
			let a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
			let t0 @ abi.t0, res @ abi.ret0

			if a0 == 0 then
				res = 0
				ret
			end
			t0 = a0
			t0 += 4095
			t0 &= -4096
			if t0 == 0 then
				res = 0
				ret
			end

			a1 = t0
			a0 = 0
			a2 = sys.PROT_READ | sys.PROT_WRITE
			a4 = -1
			a5 = 0
			if_arch x86
				mov r10d, sys.MAP_PRIVATE | sys.MAP_ANONYMOUS
			elseif_arch aarch64
				mov @a3, sys.MAP_PRIVATE | sys.MAP_ANONYMOUS
			end
			sys_trap sys.SYS_MMAP
			movi @t0, -4095
			if res >=u t0 then
				res = 0
			end
			ret
		end

	jit_write_begin:
		do
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
			let t0 @ abi.t0, res @ abi.ret0

			if a0 == 0 then
				res = -1
				ret
			end
			if a1 == 0 then
				res = -1
				ret
			end
			t0 = a1
			t0 += 4095
			t0 &= -4096
			if t0 == 0 then
				res = -1
				ret
			end
			a1 = t0
			a2 = sys.PROT_READ | sys.PROT_WRITE
			sys_trap sys.SYS_MPROTECT
			ret
		end

	jit_seal:
		do
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
			let t0 @ abi.t0, res @ abi.ret0
			let s_ptr @ abi.s0, s_size @ abi.s1

			if a0 == 0 then
				res = -1
				ret
			end
			if a1 == 0 then
				res = -1
				ret
			end
			frame save abi.lr, abi.s0, abi.s1, align 16
				s_ptr = a0
				s_size = a1
				t0 = a1
				t0 += 4095
				t0 &= -4096
				if t0 == 0 then
					res = -1
				else
					a1 = t0
					a2 = sys.PROT_READ | sys.PROT_EXEC
					sys_trap sys.SYS_MPROTECT
					if res >=s 0 then
						if_arch aarch64
							mrs x9, ctr_el0
							ubfx x10, x9, 16, 4
							mov x11, 4
							lsl x10, x11, x10
							sub x12, x10, 1
							bic x13, @s_ptr, x12
							add x14, @s_ptr, @s_size
							.a64_dc_lp:
							dc cvau, x13
							add x13, x13, x10
							cmp x13, x14
							b.lo .a64_dc_lp
							dsb ish
							and x10, x9, 15
							lsl x10, x11, x10
							sub x12, x10, 1
							bic x13, @s_ptr, x12
							.a64_ic_lp:
							ic ivau, x13
							add x13, x13, x10
							cmp x13, x14
							b.lo .a64_ic_lp
							dsb ish
							isb
						elseif_arch x86
							// x86-64 has coherent I-cache
						end
						res = 0
					end
				end
			end
			ret
		end

	jit_free:
		do
			let a0 @ abi.arg0, a1 @ abi.arg1, t0 @ abi.t0, res @ abi.ret0
			if a0 == 0 then
				res = -1
				ret
			end
			if a1 == 0 then
				res = -1
				ret
			end
			t0 = a1
			t0 += 4095
			t0 &= -4096
			if t0 == 0 then
				res = -1
				ret
			end
			a1 = t0
			tail_invoke free
		end

	jit_mirror_alloc:
		do
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
			let t0 @ abi.t0, rv0 @ abi.ret0, rv1 @ abi.ret1
			let sz @ abi.s0, fd @ abi.s1, rw @ abi.s2, rx @ abi.s3

			if a0 == 0 then
				rv0 = 0
				rv1 = 0
				ret
			end
			t0 = a0
			t0 += 4095
			t0 &= -4096
			if t0 == 0 then
				rv0 = 0
				rv1 = 0
				ret
			end

			frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, locals(name: u8[8]), align 16
				sz = t0
				fd = -1
				rw = 0
				rx = 0
				// Stack-local NUL-terminated memfd name "jit\0"
				movi @t0, 0x0074696A
				mem64[stack + frame.name] = t0
				addr_stack @a0, frame.name
				a1 = sys.MFD_CLOEXEC
				sys_trap sys.SYS_MEMFD_CREATE
				if rv0 <s 0 then
					goto .m_fail
				end
				fd = rv0

				a0 = fd
				a1 = sz
				sys_trap sys.SYS_FTRUNCATE
				if rv0 <s 0 then
					goto .m_fail
				end

				// RW mapping
				a0 = 0
				a1 = sz
				a2 = sys.PROT_READ | sys.PROT_WRITE
				a4 = fd
				a5 = 0
				if_arch x86
					mov r10d, sys.MAP_SHARED
				elseif_arch aarch64
					mov @a3, sys.MAP_SHARED
				end
				sys_trap sys.SYS_MMAP
				movi @t0, -4095
				if rv0 >=u t0 then
					goto .m_fail
				end
				rw = rv0

				// RX mapping
				a0 = 0
				a1 = sz
				a2 = sys.PROT_READ | sys.PROT_EXEC
				a4 = fd
				a5 = 0
				if_arch x86
					mov r10d, sys.MAP_SHARED
				elseif_arch aarch64
					mov @a3, sys.MAP_SHARED
				end
				sys_trap sys.SYS_MMAP
				movi @t0, -4095
				if rv0 >=u t0 then
					goto .m_fail
				end
				rx = rv0

				a0 = fd
				sys_trap sys.SYS_CLOSE
				rv0 = rw
				rv1 = rx
				goto .m_done

				.m_fail:
				if rw ~= 0 then
					a0 = rw
					a1 = sz
					sys_trap sys.SYS_MUNMAP
				end
				if fd >=s 0 then
					a0 = fd
					sys_trap sys.SYS_CLOSE
				end
				rv0 = 0
				rv1 = 0
				.m_done:
			end
			ret
		end

	jit_mirror_flush:
		do
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
			if a2 == 0 then
				ret
			end
			if_arch aarch64
				mrs x9, ctr_el0
				ubfx x10, x9, 16, 4
				mov x11, 4
				lsl x10, x11, x10
				sub x12, x10, 1
				cbz @a0, .mf_skip_dc
				and x13, @a0, x12
				adds x14, @a2, x13
				b.cs .mf_skip_dc
				bic x13, @a0, x12
				.mf_dc_lp:
				dc cvau, x13
				add x13, x13, x10
				subs x14, x14, x10
				b.hi .mf_dc_lp
				dsb ish
				.mf_skip_dc:
				and x10, x9, 15
				lsl x10, x11, x10
				sub x12, x10, 1
				cbz @a1, .mf_skip_ic
				and x13, @a1, x12
				adds x14, @a2, x13
				b.cs .mf_skip_ic
				bic x13, @a1, x12
				.mf_ic_lp:
				ic ivau, x13
				add x13, x13, x10
				subs x14, x14, x10
				b.hi .mf_ic_lp
				dsb ish
				isb
				.mf_skip_ic:
			elseif_arch x86
				// x86-64 has coherent I-cache across aliased mappings
			end
			ret
		end

	jit_mirror_free:
		do
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
			let t0 @ abi.t0, rv0 @ abi.ret0
			let rw @ abi.s0, rx @ abi.s1, sz @ abi.s2, rc @ abi.s3

			if a2 == 0 then
				rv0 = -1
				ret
			end
			t0 = a2
			t0 += 4095
			t0 &= -4096
			if t0 == 0 then
				rv0 = -1
				ret
			end

			frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, align 16
				rw = a0
				rx = a1
				sz = t0
				rc = 0
				if rx ~= 0 then
					a0 = rx
					a1 = sz
					sys_trap sys.SYS_MUNMAP
					if rv0 <s 0 then
						rc = rv0
					end
				end
				if rw ~= 0 then
					if rw ~= rx then
						a0 = rw
						a1 = sz
						sys_trap sys.SYS_MUNMAP
						if rv0 <s 0 then
							if rc == 0 then
								rc = rv0
							end
						end
					end
				end
				rv0 = rc
			end
			ret
		end

	end

elseif_abi darwin
	import "../abi/darwin.asm" as dar

	assert PROT_NONE  == dar.PROT_NONE
	assert PROT_READ  == dar.PROT_READ
	assert PROT_WRITE == dar.PROT_WRITE
	assert PROT_EXEC  == dar.PROT_EXEC

	// ---- Contracts ----

	// hydro: function alloc_rw(size: usize): *u8
	contract alloc_rw
		inputs    abi.arg0
		outputs   abi.ret0
		clobbers  abi.volatile_gp, flags
		stack_max 0
		stack_net 0
	end

	// hydro: function free(ptr: *u8, size: usize): i64
	contract free
		inputs    abi.arg0, abi.arg1
		outputs   abi.ret0
		clobbers  abi.volatile_gp, flags
		stack_max 0
		stack_net 0
	end

	// hydro: function protect(ptr: *u8, size: usize, prot: u32): i64
	contract protect
		inputs    abi.arg0, abi.arg1, abi.arg2
		outputs   abi.ret0
		clobbers  abi.volatile_gp, flags
		stack_max 0
		stack_net 0
	end

	// hydro: function remap(ptr: *u8, old_size: usize, new_size: usize): *u8
	contract remap
		inputs    abi.arg0, abi.arg1, abi.arg2
		outputs   abi.ret0
		clobbers  abi.volatile_gp, abi.lr, flags
		stack_max 64
		stack_net 0
	end

	// hydro: function mmap_raw(req_buf: *const u64): i64
	contract mmap_raw
		inputs    abi.arg0
		outputs   abi.ret0
		clobbers  abi.volatile_gp, flags
		stack_max 0
		stack_net 0
	end

	// hydro: function munmap_raw(addr: u64, length: u64): i64
	contract munmap_raw
		inputs    abi.arg0, abi.arg1
		outputs   abi.ret0
		clobbers  abi.volatile_gp, flags
		stack_max 0
		stack_net 0
	end

	contract cb_jit_wp
		callback
			inputs    abi.arg0
			outputs   none
			clobbers  abi.volatile, flags
			stack_max 0
			stack_net 0
		end

		contract cb_jit_icache
			callback
				inputs    abi.arg0, abi.arg1
				outputs   none
				clobbers  abi.volatile, flags
				stack_max 0
				stack_net 0
			end

			// hydro: function jit_alloc(size: usize): *u8
			contract jit_alloc
				inputs    abi.arg0
				outputs   abi.ret0
				clobbers  abi.volatile_gp, flags
				stack_max 0
				stack_net 0
			end

			// hydro: function jit_write_begin(ptr: *u8, size: usize, jit_procs: *const JitProcs): i64
			contract jit_write_begin
				inputs    abi.arg0, abi.arg1, abi.arg2
				outputs   abi.ret0
				clobbers  abi.volatile, abi.lr, flags
				stack_max 32
				stack_net 0
			end

			// hydro: function jit_seal(ptr: *u8, size: usize, jit_procs: *const JitProcs): i64
			contract jit_seal
				inputs    abi.arg0, abi.arg1, abi.arg2
				outputs   abi.ret0
				clobbers  abi.volatile, abi.lr, flags
				stack_max 64
				stack_net 0
			end

			// hydro: function jit_free(ptr: *u8, size: usize): i64
			contract jit_free
				inputs    abi.arg0, abi.arg1
				outputs   abi.ret0
				clobbers  abi.volatile_gp, flags
				stack_max 0
				stack_net 0
			end

			// hydro: function jit_mirror_alloc(size: usize): (*u8, *u8)
			contract jit_mirror_alloc
				inputs    abi.arg0
				outputs   abi.ret0, abi.ret1
				clobbers  abi.volatile_gp, flags
				stack_max 0
				stack_net 0
			end

			// hydro: function jit_mirror_flush(rw: *u8, rx: *u8, size: usize)
			contract jit_mirror_flush
				inputs    abi.arg0, abi.arg1, abi.arg2
				clobbers  abi.volatile_gp, flags
				stack_max 0
				stack_net 0
			end

			// hydro: function jit_mirror_free(rw: *u8, rx: *u8, size: usize): i64
			contract jit_mirror_free
				inputs    abi.arg0, abi.arg1, abi.arg2
				outputs   abi.ret0
				clobbers  abi.volatile_gp, flags
				stack_max 0
				stack_net 0
			end

			region text, align=16

			if_arch aarch64
				align 4
				alloc_rw:
					cbz x0, .dar_a64_alloc_zero
					mov x1, x0
					mov x0, 0
					mov x2, dar.PROT_READ | dar.PROT_WRITE
					mov x3, dar.MAP_PRIV_ANON
					mov x4, -1
					mov x5, 0
					mov x16, dar.SYS_MMAP
					svc 0x80
					b.cc .dar_a64_alloc_ok
					mov x0, 0
				.dar_a64_alloc_ok:
					ret
				.dar_a64_alloc_zero:
					mov x0, 0
					ret

					align 4
				free:
					mov x16, dar.SYS_MUNMAP
					svc 0x80
					b.cc .dar_a64_free_ok
					neg x0, x0
				.dar_a64_free_ok:
					ret

					align 4
				protect:
					mov x16, dar.SYS_MPROTECT
					svc 0x80
					b.cc .dar_a64_prot_ok
					neg x0, x0
				.dar_a64_prot_ok:
					ret

					align 4
				remap:
					cbz x0, .dar_a64_rm_zero
					cbz x1, .dar_a64_rm_zero
					cbz x2, .dar_a64_rm_zero
					frame save x29, x30, x19, x20, x21, x22 align 16
						mov x19, x0
						mov x20, x1
						mov x21, x2

						mov x0, x21
						bl alloc_rw
						cbz x0, .dar_a64_rm_ret
						mov x22, x0

						// copy_len = min(old_sz, new_sz)
						mov x9, x20
						cmp x21, x9
						csel x9, x21, x9, lo

						mov x10, x22
						mov x11, x19
					.dar_a64_cp8:
						cmp x9, 8
						b.lo .dar_a64_cp1
						ldr x12, [x11], 8
						str x12, [x10], 8
						sub x9, x9, 8
						b .dar_a64_cp8
					.dar_a64_cp1:
						cbz x9, .dar_a64_cp_done
						ldrb w12, [x11], 1
						strb w12, [x10], 1
						sub x9, x9, 1
						b .dar_a64_cp1
					.dar_a64_cp_done:
						mov x0, x19
						mov x1, x20
						bl free
						mov x0, x22
					.dar_a64_rm_ret:
					end
					ret
				.dar_a64_rm_zero:
					mov x0, 0
					ret

					align 4
				mmap_raw:
					mov x9, x0
					mov x0, 0
					ldr x1, [x9, 0]
					ldr x2, [x9, 8]
					ldr x3, [x9, 16]
					ldr x4, [x9, 24]
					ldr x5, [x9, 32]
					mov x16, dar.SYS_MMAP
					svc 0x80
					b.cc .dar_a64_mraw_ok
					neg x0, x0
				.dar_a64_mraw_ok:
					ret

					align 4
				munmap_raw:
					mov x16, dar.SYS_MUNMAP
					svc 0x80
					b.cc .dar_a64_munraw_ok
					neg x0, x0
				.dar_a64_munraw_ok:
					ret

				elseif_arch x86_64
					align 16
				alloc_rw:
					test rdi, rdi
					jz .dar_x64_alloc_zero
					mov rsi, rdi
					xor edi, edi
					mov edx, dar.PROT_READ | dar.PROT_WRITE
					mov r10d, dar.MAP_PRIV_ANON
					mov r8, -1
					xor r9d, r9d
					mov eax, 0x2000000 | dar.SYS_MMAP
					syscall
					jnc .dar_x64_alloc_ok
					xor eax, eax
				.dar_x64_alloc_ok:
					ret
				.dar_x64_alloc_zero:
					xor eax, eax
					ret

					align 16
				free:
					mov eax, 0x2000000 | dar.SYS_MUNMAP
					syscall
					jnc .dar_x64_free_ok
					neg rax
				.dar_x64_free_ok:
					ret

					align 16
				protect:
					mov eax, 0x2000000 | dar.SYS_MPROTECT
					syscall
					jnc .dar_x64_prot_ok
					neg rax
				.dar_x64_prot_ok:
					ret

					align 16
				remap:
					test rdi, rdi
					jz .dar_x64_rm_zero
					test rsi, rsi
					jz .dar_x64_rm_zero
					test rdx, rdx
					jz .dar_x64_rm_zero
					frame save rbx, r12, r13, r14 align 16
						mov rbx, rdi
						mov r12, rsi
						mov r13, rdx

						mov rdi, r13
						call alloc_rw
						test rax, rax
						jz .dar_x64_rm_ret
						mov r14, rax

						// copy_len = min(old_sz, new_sz)
						mov r9, r12
						cmp r13, r9
						cmovb r9, r13

						mov r10, r14
						mov r11, rbx
					.dar_x64_cp8:
						cmp r9, 8
						jb .dar_x64_cp1
						mov rax, [r11]
						mov [r10], rax
						add r11, 8
						add r10, 8
						sub r9, 8
						jmp .dar_x64_cp8
					.dar_x64_cp1:
						test r9, r9
						jz .dar_x64_cp_done
						mov al, [r11]
						mov [r10], al
						inc r11
						inc r10
						dec r9
						jmp .dar_x64_cp1
					.dar_x64_cp_done:
						mov rdi, rbx
						mov rsi, r12
						call free
						mov rax, r14
					.dar_x64_rm_ret:
					end
					ret
				.dar_x64_rm_zero:
					xor eax, eax
					ret

					align 16
				mmap_raw:
					mov rsi, qword [rdi + 0]
					mov rdx, qword [rdi + 8]
					mov r10, qword [rdi + 16]
					mov r8, qword [rdi + 24]
					mov r9, qword [rdi + 32]
					xor edi, edi
					mov eax, 0x2000000 | dar.SYS_MMAP
					syscall
					jnc .dar_x64_mraw_ok
					neg rax
				.dar_x64_mraw_ok:
					ret

					align 16
				munmap_raw:
					mov eax, 0x2000000 | dar.SYS_MUNMAP
					syscall
					jnc .dar_x64_munraw_ok
					neg rax
				.dar_x64_munraw_ok:
					ret
				else
					assert 0
			end

			end

			region text_jit, exec, align=16

			if_arch aarch64
				align 4
				jit_alloc:
					cbz x0, .dar_a64_jalloc_zero
					mov x9, 16383
					add x1, x0, x9
					and x1, x1, ~16383
					cbz x1, .dar_a64_jalloc_zero
					mov x0, 0
					mov x2, dar.PROT_READ | dar.PROT_WRITE | dar.PROT_EXEC
					mov x3, dar.MAP_PRIV_ANON | dar.MAP_JIT
					mov x4, -1
					mov x5, 0
					mov x16, dar.SYS_MMAP
					svc 0x80
					b.cc .dar_a64_jalloc_ok
					mov x0, 0
				.dar_a64_jalloc_ok:
					ret
				.dar_a64_jalloc_zero:
					mov x0, 0
					ret

					align 4
				jit_write_begin:
					cbz x0, .dar_a64_jwb_err
					cbz x1, .dar_a64_jwb_err
					cbz x2, .dar_a64_jwb_err
					ldr x9, [x2, JitProcs.pthread_jit_write_protect_np]
					cbz x9, .dar_a64_jwb_err
					frame save x29, x30 align 16
						mov x0, 0
						blr x9 // advise:contract cb_jit_wp
					end
					mov x0, 0
					ret
				.dar_a64_jwb_err:
					mov x0, -1
					ret

					align 4
				jit_seal:
					cbz x0, .dar_a64_js_err
					cbz x1, .dar_a64_js_err
					cbz x2, .dar_a64_js_err
					ldr x9, [x2, JitProcs.pthread_jit_write_protect_np]
					cbz x9, .dar_a64_js_err
					ldr x10, [x2, JitProcs.sys_icache_invalidate]
					cbz x10, .dar_a64_js_err
					frame save x29, x30, x19, x20, x21 align 16
						mov x19, x0
						mov x20, x1
						mov x21, x2
						mov x0, 1
						blr x9 // advise:contract cb_jit_wp
						ldr x9, [x21, JitProcs.sys_icache_invalidate]
						mov x0, x19
						mov x1, x20
						blr x9 // advise:contract cb_jit_icache
					end
					mov x0, 0
					ret
				.dar_a64_js_err:
					mov x0, -1
					ret

					align 4
				jit_free:
					cbz x0, .dar_a64_jfree_err
					cbz x1, .dar_a64_jfree_err
					mov x9, 16383
					add x1, x1, x9
					and x1, x1, ~16383
					cbz x1, .dar_a64_jfree_err
					b free
				.dar_a64_jfree_err:
					mov x0, -1
					ret

					align 4
				jit_mirror_alloc:
					mov x0, 0
					mov x1, 0
					ret

					align 4
				jit_mirror_flush:
					ret

					align 4
				jit_mirror_free:
					mov x0, -1
					ret

				elseif_arch x86_64
					align 16
				jit_alloc:
					test rdi, rdi
					jz .dar_x64_jalloc_zero
					lea rsi, [rdi + 4095]
					and rsi, -4096
					jz .dar_x64_jalloc_zero
					xor edi, edi
					mov edx, dar.PROT_READ | dar.PROT_WRITE | dar.PROT_EXEC
					mov r10d, dar.MAP_PRIV_ANON | dar.MAP_JIT
					mov r8, -1
					xor r9d, r9d
					mov eax, 0x2000000 | dar.SYS_MMAP
					syscall
					jnc .dar_x64_jalloc_ok
					xor eax, eax
				.dar_x64_jalloc_ok:
					ret
				.dar_x64_jalloc_zero:
					xor eax, eax
					ret

					align 16
				jit_write_begin:
					test rdi, rdi
					jz .dar_x64_jwb_err
					test rsi, rsi
					jz .dar_x64_jwb_err
					test rdx, rdx
					jz .dar_x64_jwb_ok
					mov rax, [rdx + JitProcs.pthread_jit_write_protect_np]
					test rax, rax
					jz .dar_x64_jwb_ok
					frame align 16
						xor edi, edi
						call rax // advise:contract cb_jit_wp
					end
				.dar_x64_jwb_ok:
					xor eax, eax
					ret
				.dar_x64_jwb_err:
					mov rax, -1
					ret

					align 16
				jit_seal:
					test rdi, rdi
					jz .dar_x64_js_err
					test rsi, rsi
					jz .dar_x64_js_err
					test rdx, rdx
					jz .dar_x64_js_ok
					frame save rbx, r12, r13 align 16
						mov rbx, rdi
						mov r12, rsi
						mov r13, rdx
						mov rax, [r13 + JitProcs.pthread_jit_write_protect_np]
						test rax, rax
						jz .dar_x64_js_ic
						mov edi, 1
						call rax // advise:contract cb_jit_wp
					.dar_x64_js_ic:
						mov rax, [r13 + JitProcs.sys_icache_invalidate]
						test rax, rax
						jz .dar_x64_js_done
						mov rdi, rbx
						mov rsi, r12
						call rax // advise:contract cb_jit_icache
					.dar_x64_js_done:
					end
				.dar_x64_js_ok:
					xor eax, eax
					ret
				.dar_x64_js_err:
					mov rax, -1
					ret

					align 16
				jit_free:
					test rdi, rdi
					jz .dar_x64_jfree_err
					test rsi, rsi
					jz .dar_x64_jfree_err
					add rsi, 4095
					and rsi, -4096
					jz .dar_x64_jfree_err
					jmp free
				.dar_x64_jfree_err:
					mov rax, -1
					ret

					align 16
				jit_mirror_alloc:
					xor eax, eax
					xor edx, edx
					ret

					align 16
				jit_mirror_flush:
					ret

					align 16
				jit_mirror_free:
					mov rax, -1
					ret
				else
					assert 0
			end

			end

		elseif_abi win64
			import "../abi/win32.asm" as w32

			// ---- Callback & Public Contracts ----

			contract iat_VirtualAlloc
				callback
					inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
					outputs   abi.ret0
					clobbers  abi.volatile, flags
					stack_max 0
					stack_net 0
				end

				contract iat_VirtualFree
					callback
						inputs    abi.arg0, abi.arg1, abi.arg2
						outputs   abi.ret0
						clobbers  abi.volatile, flags
						stack_max 0
						stack_net 0
					end

					contract iat_VirtualProtect
						callback
							inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
							outputs   abi.ret0
							clobbers  abi.volatile, flags
							stack_max 0
							stack_net 0
						end

						contract iat_FlushInstructionCache
							callback
								inputs    abi.arg0, abi.arg1, abi.arg2
								outputs   abi.ret0
								clobbers  abi.volatile, flags
								stack_max 0
								stack_net 0
							end

							// hydro: function alloc_rw(size: usize): *u8
							contract alloc_rw
								inputs    abi.arg0
								outputs   abi.ret0
								clobbers  abi.volatile, abi.lr, flags
								stack_max 48
								stack_net 0
							end

							// hydro: function free(ptr: *u8, size: usize): i64
							contract free
								inputs    abi.arg0, abi.arg1
								outputs   abi.ret0
								clobbers  abi.volatile, abi.lr, flags
								stack_max 48
								stack_net 0
							end

							// hydro: function protect(ptr: *u8, size: usize, prot: u32): i64
							contract protect
								inputs    abi.arg0, abi.arg1, abi.arg2
								outputs   abi.ret0
								clobbers  abi.volatile, abi.lr, flags
								stack_max 80
								stack_net 0
							end

							// hydro: function remap(ptr: *u8, old_size: usize, new_size: usize): *u8
							contract remap
								inputs    abi.arg0, abi.arg1, abi.arg2
								outputs   abi.ret0
								clobbers  abi.volatile, abi.lr, flags
								stack_max 128
								stack_net 0
							end

							// hydro: function jit_alloc(size: usize): *u8
							contract jit_alloc
								inputs    abi.arg0
								outputs   abi.ret0
								clobbers  abi.volatile, abi.lr, flags
								stack_max 48
								stack_net 0
							end

							// hydro: function jit_write_begin(ptr: *u8, size: usize, jit_procs: *const JitProcs): i64
							contract jit_write_begin
								inputs    abi.arg0, abi.arg1, abi.arg2
								outputs   abi.ret0
								clobbers  abi.volatile, abi.lr, flags
								stack_max 80
								stack_net 0
							end

							// hydro: function jit_seal(ptr: *u8, size: usize, jit_procs: *const JitProcs): i64
							contract jit_seal
								inputs    abi.arg0, abi.arg1, abi.arg2
								outputs   abi.ret0
								clobbers  abi.volatile, abi.lr, flags
								stack_max 96
								stack_net 0
							end

							// hydro: function jit_free(ptr: *u8, size: usize): i64
							contract jit_free
								inputs    abi.arg0, abi.arg1
								outputs   abi.ret0
								clobbers  abi.volatile, abi.lr, flags
								stack_max 48
								stack_net 0
							end

							// hydro: function jit_mirror_alloc(size: usize): (*u8, *u8)
							contract jit_mirror_alloc
								inputs    abi.arg0
								outputs   abi.ret0, abi.ret1
								clobbers  abi.volatile_gp, flags
								stack_max 0
								stack_net 0
							end

							// hydro: function jit_mirror_flush(rw: *u8, rx: *u8, size: usize)
							contract jit_mirror_flush
								inputs    abi.arg0, abi.arg1, abi.arg2
								clobbers  abi.volatile_gp, flags
								stack_max 0
								stack_net 0
							end

							// hydro: function jit_mirror_free(rw: *u8, rx: *u8, size: usize): i64
							contract jit_mirror_free
								inputs    abi.arg0, abi.arg1, abi.arg2
								outputs   abi.ret0
								clobbers  abi.volatile_gp, flags
								stack_max 0
								stack_net 0
							end

							region text, align=16

							if_arch aarch64
								align 4
								alloc_rw:
									cbz x0, .w64a_alloc_zero
									frame save x29, x30 align 16
										mov x1, x0
										mov x0, 0
										mov w2, w32.MEM_COMMIT | w32.MEM_RESERVE
										mov w3, w32.PAGE_READWRITE
										call [iat_VirtualAlloc] using x8
									end
									ret
								.w64a_alloc_zero:
									mov x0, 0
									ret

									align 4
								free:
									frame save x29, x30 align 16
										mov x1, 0
										mov w2, w32.MEM_RELEASE
										call [iat_VirtualFree] using x8
										cbz w0, .w64a_free_err
										mov x0, 0
										b .w64a_free_ret
									.w64a_free_err:
										mov x0, -1
									.w64a_free_ret:
									end
									ret

									align 4
								protect:
									cmp w2, 7
									b.hi .w64a_prot_bad
									frame save x29, x30, locals(old_prot: u32) align 16
										str wzr, [sp, frame.old_prot]
										mov w9, w2
										cmp w9, 0
										b.eq .w64a_p0
										cmp w9, 1
										b.eq .w64a_p1
										cmp w9, 2
										b.eq .w64a_p23
										cmp w9, 3
										b.eq .w64a_p23
										cmp w9, 4
										b.eq .w64a_p4
										cmp w9, 5
										b.eq .w64a_p5
										mov w2, w32.PAGE_EXECUTE_READWRITE
										b .w64a_pgo
									.w64a_p0:
										mov w2, w32.PAGE_NOACCESS
										b .w64a_pgo
									.w64a_p1:
										mov w2, w32.PAGE_READONLY
										b .w64a_pgo
									.w64a_p23:
										mov w2, w32.PAGE_READWRITE
										b .w64a_pgo
									.w64a_p4:
										mov w2, w32.PAGE_EXECUTE
										b .w64a_pgo
									.w64a_p5:
										mov w2, w32.PAGE_EXECUTE_READ
									.w64a_pgo:
										add x3, sp, frame.old_prot
										call [iat_VirtualProtect] using x8
										cbz w0, .w64a_prot_err
										mov x0, 0
										b .w64a_prot_ret
									.w64a_prot_err:
										mov x0, -1
									.w64a_prot_ret:
									end
									ret
								.w64a_prot_bad:
									mov x0, -1
									ret

									align 4
								remap:
									cbz x0, .w64a_rm_zero
									cbz x1, .w64a_rm_zero
									cbz x2, .w64a_rm_zero
									frame save x29, x30, x19, x20, x21, x22 align 16
										mov x19, x0
										mov x20, x1
										mov x21, x2

										mov x0, x21
										bl alloc_rw
										cbz x0, .w64a_rm_ret
										mov x22, x0

										// copy_len = min(old_sz, new_sz)
										mov x9, x20
										cmp x21, x9
										csel x9, x21, x9, lo

										mov x10, x22
										mov x11, x19
									.w64a_cp8:
										cmp x9, 8
										b.lo .w64a_cp1
										ldr x12, [x11], 8
										str x12, [x10], 8
										sub x9, x9, 8
										b .w64a_cp8
									.w64a_cp1:
										cbz x9, .w64a_cp_done
										ldrb w12, [x11], 1
										strb w12, [x10], 1
										sub x9, x9, 1
										b .w64a_cp1
									.w64a_cp_done:
										mov x0, x19
										mov x1, x20
										bl free
										mov x0, x22
									.w64a_rm_ret:
									end
									ret
								.w64a_rm_zero:
									mov x0, 0
									ret

								elseif_arch x86_64
									align 16
								alloc_rw:
									test rcx, rcx
									jz .w64x_alloc_zero
									frame outargs 32 align 16
										mov rdx, rcx
										xor ecx, ecx
										mov r8d, w32.MEM_COMMIT | w32.MEM_RESERVE
										mov r9d, w32.PAGE_READWRITE
										call [iat_VirtualAlloc] // advise:contract iat_VirtualAlloc
									end
									ret
								.w64x_alloc_zero:
									xor eax, eax
									ret

									align 16
								free:
									frame outargs 32 align 16
										xor edx, edx
										mov r8d, w32.MEM_RELEASE
										call [iat_VirtualFree] // advise:contract iat_VirtualFree
										test eax, eax
										jz .w64x_free_err
										xor eax, eax
										jmp .w64x_free_ret
									.w64x_free_err:
										mov rax, -1
									.w64x_free_ret:
									end
									ret

									align 16
								protect:
									cmp r8d, 7
									ja .w64x_prot_bad
									frame outargs 32, locals(old_prot: u32) align 16
										mov dword [rsp + frame.old_prot], 0
										cmp r8d, 0
										je .w64x_p0
										cmp r8d, 1
										je .w64x_p1
										cmp r8d, 2
										je .w64x_p23
										cmp r8d, 3
										je .w64x_p23
										cmp r8d, 4
										je .w64x_p4
										cmp r8d, 5
										je .w64x_p5
										mov r8d, w32.PAGE_EXECUTE_READWRITE
										jmp .w64x_pgo
									.w64x_p0:
										mov r8d, w32.PAGE_NOACCESS
										jmp .w64x_pgo
									.w64x_p1:
										mov r8d, w32.PAGE_READONLY
										jmp .w64x_pgo
									.w64x_p23:
										mov r8d, w32.PAGE_READWRITE
										jmp .w64x_pgo
									.w64x_p4:
										mov r8d, w32.PAGE_EXECUTE
										jmp .w64x_pgo
									.w64x_p5:
										mov r8d, w32.PAGE_EXECUTE_READ
									.w64x_pgo:
										lea r9, [rsp + frame.old_prot]
										call [iat_VirtualProtect] // advise:contract iat_VirtualProtect
										test eax, eax
										jz .w64x_prot_err
										xor eax, eax
										jmp .w64x_prot_ret
									.w64x_prot_err:
										mov rax, -1
									.w64x_prot_ret:
									end
									ret
								.w64x_prot_bad:
									mov rax, -1
									ret

									align 16
								remap:
									test rcx, rcx
									jz .w64x_rm_zero
									test rdx, rdx
									jz .w64x_rm_zero
									test r8, r8
									jz .w64x_rm_zero
									frame save rbx, r12, r13, r14, outargs 32 align 16
										mov rbx, rcx
										mov r12, rdx
										mov r13, r8

										mov rcx, r13
										call alloc_rw
										test rax, rax
										jz .w64x_rm_ret
										mov r14, rax

										// copy_len = min(old_sz, new_sz)
										mov r9, r12
										cmp r13, r9
										cmovb r9, r13

										mov r10, r14
										mov r11, rbx
									.w64x_cp8:
										cmp r9, 8
										jb .w64x_cp1
										mov rax, [r11]
										mov [r10], rax
										add r11, 8
										add r10, 8
										sub r9, 8
										jmp .w64x_cp8
									.w64x_cp1:
										test r9, r9
										jz .w64x_cp_done
										mov al, [r11]
										mov [r10], al
										inc r11
										inc r10
										dec r9
										jmp .w64x_cp1
									.w64x_cp_done:
										mov rcx, rbx
										mov rdx, r12
										call free
										mov rax, r14
									.w64x_rm_ret:
									end
									ret
								.w64x_rm_zero:
									xor eax, eax
									ret
								else
									assert 0
							end

							end

							region text_jit, exec, align=16

							if_arch aarch64
								align 4
								jit_alloc:
									cbz x0, .w64a_jalloc_zero
									add x1, x0, 4095
									and x1, x1, ~4095
									cbz x1, .w64a_jalloc_zero
									frame save x29, x30 align 16
										mov x0, 0
										mov w2, w32.MEM_COMMIT | w32.MEM_RESERVE
										mov w3, w32.PAGE_READWRITE
										call [iat_VirtualAlloc] using x8
									end
									ret
								.w64a_jalloc_zero:
									mov x0, 0
									ret

									align 4
								jit_write_begin:
									cbz x0, .w64a_jwb_err
									cbz x1, .w64a_jwb_err
									add x1, x1, 4095
									and x1, x1, ~4095
									cbz x1, .w64a_jwb_err
									frame save x29, x30, locals(old_prot: u32) align 16
										str wzr, [sp, frame.old_prot]
										mov w2, w32.PAGE_READWRITE
										add x3, sp, frame.old_prot
										call [iat_VirtualProtect] using x8
										cbz w0, .w64a_jwb_fail
										mov x0, 0
										b .w64a_jwb_ret
									.w64a_jwb_fail:
										mov x0, -1
									.w64a_jwb_ret:
									end
									ret
								.w64a_jwb_err:
									mov x0, -1
									ret

									align 4
								jit_seal:
									cbz x0, .w64a_js_err
									cbz x1, .w64a_js_err
									add x9, x1, 4095
									and x9, x9, ~4095
									cbz x9, .w64a_js_err
									frame save x29, x30, x19, x20, locals(old_prot: u32) align 16
										mov x19, x0
										mov x20, x1
										str wzr, [sp, frame.old_prot]
										mov x1, x9
										mov w2, w32.PAGE_EXECUTE_READ
										add x3, sp, frame.old_prot
										call [iat_VirtualProtect] using x8
										cbz w0, .w64a_js_fail
										mov x0, -1
										mov x1, x19
										mov x2, x20
										call [iat_FlushInstructionCache] using x8
										cbz w0, .w64a_js_fail
										mov x0, 0
										b .w64a_js_ret
									.w64a_js_fail:
										mov x0, -1
									.w64a_js_ret:
									end
									ret
								.w64a_js_err:
									mov x0, -1
									ret

									align 4
								jit_free:
									cbz x0, .w64a_jfree_err
									cbz x1, .w64a_jfree_err
									b free
								.w64a_jfree_err:
									mov x0, -1
									ret

									align 4
								jit_mirror_alloc:
									mov x0, 0
									mov x1, 0
									ret

									align 4
								jit_mirror_flush:
									ret

									align 4
								jit_mirror_free:
									mov x0, -1
									ret

								elseif_arch x86_64
									align 16
								jit_alloc:
									test rcx, rcx
									jz .w64x_jalloc_zero
									lea rdx, [rcx + 4095]
									and rdx, -4096
									jz .w64x_jalloc_zero
									frame outargs 32 align 16
										xor ecx, ecx
										mov r8d, w32.MEM_COMMIT | w32.MEM_RESERVE
										mov r9d, w32.PAGE_READWRITE
										call [iat_VirtualAlloc] // advise:contract iat_VirtualAlloc
									end
									ret
								.w64x_jalloc_zero:
									xor eax, eax
									ret

									align 16
								jit_write_begin:
									test rcx, rcx
									jz .w64x_jwb_err
									test rdx, rdx
									jz .w64x_jwb_err
									add rdx, 4095
									and rdx, -4096
									jz .w64x_jwb_err
									frame outargs 32, locals(old_prot: u32) align 16
										mov dword [rsp + frame.old_prot], 0
										mov r8d, w32.PAGE_READWRITE
										lea r9, [rsp + frame.old_prot]
										call [iat_VirtualProtect] // advise:contract iat_VirtualProtect
										test eax, eax
										jz .w64x_jwb_fail
										xor eax, eax
										jmp .w64x_jwb_ret
									.w64x_jwb_fail:
										mov rax, -1
									.w64x_jwb_ret:
									end
									ret
								.w64x_jwb_err:
									mov rax, -1
									ret

									align 16
								jit_seal:
									test rcx, rcx
									jz .w64x_js_err
									test rdx, rdx
									jz .w64x_js_err
									lea r10, [rdx + 4095]
									and r10, -4096
									jz .w64x_js_err
									frame save rbx, r12, outargs 32, locals(old_prot: u32) align 16
										mov rbx, rcx
										mov r12, rdx
										mov dword [rsp + frame.old_prot], 0
										mov rdx, r10
										mov r8d, w32.PAGE_EXECUTE_READ
										lea r9, [rsp + frame.old_prot]
										call [iat_VirtualProtect] // advise:contract iat_VirtualProtect
										test eax, eax
										jz .w64x_js_fail
										mov rcx, -1
										mov rdx, rbx
										mov r8, r12
										call [iat_FlushInstructionCache] // advise:contract iat_FlushInstructionCache
										test eax, eax
										jz .w64x_js_fail
										xor eax, eax
										jmp .w64x_js_ret
									.w64x_js_fail:
										mov rax, -1
									.w64x_js_ret:
									end
									ret
								.w64x_js_err:
									mov rax, -1
									ret

									align 16
								jit_free:
									test rcx, rcx
									jz .w64x_jfree_err
									test rdx, rdx
									jz .w64x_jfree_err
									jmp free
								.w64x_jfree_err:
									mov rax, -1
									ret

									align 16
								jit_mirror_alloc:
									xor eax, eax
									xor edx, edx
									ret

									align 16
								jit_mirror_flush:
									ret

									align 16
								jit_mirror_free:
									mov rax, -1
									ret
								else
									assert 0
							end

							end

							// ---- Composable PE32+ Import Regions for KERNEL32.dll ----
							dll_import wvm, "KERNEL32.dll"
								VirtualAlloc
								VirtualFree
								VirtualProtect
								FlushInstructionCache
							end

							region iat, align=8
								emit wvm_iat
								emit memory.memory_iat
							end

							region idt, align=4
								emit wvm_idt
								emit memory.memory_idt
							end

							region rdata, align=8
								emit wvm_rdata
								emit memory.memory_rdata
							end

							region flat_imports, align=8
								emit_once iat
								emit_once idt
								emit_once rdata
							end

						else
							assert 0
						end
