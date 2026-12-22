// Portable variable shifts + unsigned umulh runtime oracle (Issue #277)
import "std/abi/linux.asm" as sys
import "std/elf64_exe.asm" as elf_exe

org 0x400000
emit elf_exe.wx(entry=_start, text_end=_text_end, mem_end=_mem_end)

contract fail_exit
	inputs    abi.arg0
	clobbers  abi.volatile_gp, flags
	stack_max 0
	stack_net 0
end

contract test_shifts
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 128
	stack_net 0
end

contract test_umulh
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 128
	stack_net 0
end

region text, align=16

fail_exit:
	do
		let code @ abi.arg0
		sys_trap sys.SYS_EXIT
		ret
	end

test_shifts:
	do
		let x @ abi.arg0, c @ abi.arg1, z @ abi.arg2, q @ abi.arg3
		let e @ abi.t0, t @ abi.t1, r @ abi.ret0

		// 64-bit logical left / right, count 7
		movi @x, 0x123456789abcdef0
		c = 7
		x <<= c
		movi @e, 0x1a2b3c4d5e6f7800
		if x ~= e then
			r = 1
			goto .sh_done
		end
		if c ~= 7 then
			r = 2
			goto .sh_done
		end
		movi @x, 0x123456789abcdef0
		c = 7
		x >>= c
		movi @e, 0x2468acf13579bd
		if x ~= e then
			r = 3
			goto .sh_done
		end

		// 64-bit arithmetic right: sign fill
		movi @x, 0x8000000000000000
		c = 4
		x >>s= c
		movi @e, 0xf800000000000000
		if x ~= e then
			r = 4
			goto .sh_done
		end

		// 64-bit logical right of same value
		movi @x, 0x8000000000000000
		c = 4
		x >>= c
		movi @e, 0x0800000000000000
		if x ~= e then
			r = 5
			goto .sh_done
		end

		// count 0 preserves value on all three shifts
		movi @x, 0x123456789abcdef0
		c = 0
		x <<= c
		x >>= c
		x >>s= c
		movi @e, 0x123456789abcdef0
		if x ~= e then
			r = 6
			goto .sh_done
		end

		// count 64/65 are masked modulo 64
		movi @x, 0x123456789abcdef0
		c = 64
		x <<= c
		movi @e, 0x123456789abcdef0
		if x ~= e then
			r = 7
			goto .sh_done
		end
		c = 65
		x <<= c
		movi @e, 0x2468acf13579bde0
		if x ~= e then
			r = 8
			goto .sh_done
		end
		movi @x, 0x123456789abcdef0
		c = 63
		x >>= c
		if x ~= 0 then
			r = 9
			goto .sh_done
		end

		// :32 views zero-extend results and mask counts modulo 32
		movi @x, 0xffffffff12345678
		c = 4
		x:32 <<= c:32
		movi @e, 0x23456780
		if x ~= e then
			r = 10
			goto .sh_done
		end
		movi @x, 0xffffffff80000001
		c = 1
		x:32 >>= c:32
		movi @e, 0x40000000
		if x ~= e then
			r = 11
			goto .sh_done
		end
		movi @x, 0xffffffff80000000
		c = 4
		x:32 >>s= c:32
		movi @e, 0xf8000000
		if x ~= e then
			r = 12
			goto .sh_done
		end
		// Count 32 masks to 0 but :32 write still zero-extends upper bits
		movi @x, 0xffffffff12345678
		c = 32
		x:32 <<= c:32
		movi @e, 0x12345678
		if x ~= e then
			r = 13
			goto .sh_done
		end

		// d == count aliases (same physical register)
		x = 6
		x <<= x
		movi @e, 384
		if x ~= e then
			r = 14
			goto .sh_done
		end
		x = 34
		x:32 <<= x:32
		movi @e, 136
		if x ~= e then
			r = 15
			goto .sh_done
		end
		movi @x, 0x80000001
		x:32 >>= x:32
		movi @e, 0x40000000
		if x ~= e then
			r = 16
			goto .sh_done
		end
		movi @x, 0x80000001
		x:32 >>s= x:32
		movi @e, 0xc0000000
		if x ~= e then
			r = 17
			goto .sh_done
		end

		// Destination in rcx on sysv_x64 (abi.arg3); count preserved
		movi @q, 0x123456789abcdef0
		c = 7
		q <<= c
		movi @e, 0x1a2b3c4d5e6f7800
		if q ~= e then
			r = 18
			goto .sh_done
		end
		if c ~= 7 then
			r = 19
			goto .sh_done
		end
		movi @q, 0x8000000000000000
		c = 4
		q >>s= c
		movi @e, 0xf800000000000000
		if q ~= e then
			r = 20
			goto .sh_done
		end
		movi @q, 0xffffffff12345678
		c = 4
		q:32 <<= c:32
		movi @e, 0x23456780
		if q ~= e then
			r = 21
			goto .sh_done
		end

		// Destination in rcx and count in rdx on sysv_x64; both preserved
		movi @q, 0x0123456789abcdef
		movi @z, 7
		q <<= z
		movi @e, 0x91a2b3c4d5e6f780
		if q ~= e then
			r = 22
			goto .sh_done
		end
		if z ~= 7 then
			r = 23
			goto .sh_done
		end
		movi @q, 0x0123456789abcdef
		movi @z, 9
		q >>= z
		movi @e, 0x91a2b3c4d5e6
		if q ~= e then
			r = 24
			goto .sh_done
		end
		movi @q, 0x0123456789abcdef
		movi @z, 4
		q >>s= z
		movi @e, 0x00123456789abcde
		if q ~= e then
			r = 25
			goto .sh_done
		end

		// Count in rcx on sysv_x64 (abi.arg3); count preserved
		movi @x, 0x123456789abcdef0
		q = 7
		x >>= q
		movi @e, 0x2468acf13579bd
		if x ~= e then
			r = 26
			goto .sh_done
		end
		if q ~= 7 then
			r = 27
			goto .sh_done
		end

		// d == count in rcx
		q = 6
		q <<= q
		movi @e, 384
		if q ~= e then
			r = 28
			goto .sh_done
		end

		// Legacy arithmetic-right spelling `>>>=` still accepts variable counts
		movi @x, 0x8000000000000000
		c = 4
		x >>>= c
		movi @e, 0xf800000000000000
		if x ~= e then
			r = 29
			goto .sh_done
		end
		movi @x, 0xffffffff80000000
		c = 4
		x:32 >>>= c:32
		movi @e, 0xf8000000
		if x ~= e then
			r = 30
			goto .sh_done
		end

		r = 0
		.sh_done:
		ret
	end

test_umulh:
	do
		let a @ abi.arg0, b @ abi.arg1, c @ abi.arg2, d @ abi.arg3
		let t @ abi.t0, u @ abi.t1, w @ abi.ret1, r @ abi.ret0

		// Basic high-half products (destination ret0/rax)
		movi @a, 1
		movi @b, 0xffffffffffffffff
		r = umulh(a, b)
		if r ~= 0 then
			r = 1
			goto .um_done
		end
		movi @a, 0xffffffffffffffff
		movi @b, 0xffffffffffffffff
		r = umulh(a, b)
		movi @u, 0xfffffffffffffffe
		if r ~= u then
			r = 2
			goto .um_done
		end
		movi @a, 0x8000000000000000
		movi @b, 2
		r = umulh(a, b)
		if r ~= 1 then
			r = 3
			goto .um_done
		end
		movi @a, 0x123456789abcdef0
		movi @b, 0xfedcba9876543210
		r = umulh(a, b)
		movi @u, 0x121fa00ad77d7422
		if r ~= u then
			r = 4
			goto .um_done
		end

		// Destination in general t0; inputs preserved
		movi @a, 0x8ac7230489e80000
		movi @b, 0x8ac7230489e80000
		t = umulh(a, b)
		movi @u, 0x4b3b4ca85a86c47a
		if t ~= u then
			r = 5
			goto .um_done
		end
		if a ~= b then
			r = 6
			goto .um_done
		end

		// Destination in rdx on sysv_x64 (ret1) and b alias on AArch64
		movi @a, 0x100000000
		movi @b, 0x100000000
		w = umulh(a, b)
		if w ~= 1 then
			r = 7
			goto .um_done
		end
		movi @u, 0x100000000
		if a ~= u then
			r = 8
			goto .um_done
		end

		// Destination in rcx on sysv_x64 (abi.arg3)
		movi @a, 0x28f5c28f5c28f5c3
		movi @b, 0x28f5c28f5c28f5c3
		d = umulh(a, b)
		movi @u, 0x68db8bac710cb29
		if d ~= u then
			r = 9
			goto .um_done
		end

		// a == b alias
		movi @a, 0x123456789abcdef0
		t = umulh(a, a)
		movi @u, 0x14b66dc33f6acdc
		if t ~= u then
			r = 10
			goto .um_done
		end

		// d == a
		movi @t, 0xffffffffffffffff
		movi @b, 0xffffffffffffffff
		t = umulh(t, b)
		movi @u, 0xfffffffffffffffe
		if t ~= u then
			r = 11
			goto .um_done
		end
		movi @u, 0xffffffffffffffff
		if b ~= u then
			r = 12
			goto .um_done
		end

		// d == b
		movi @a, 3
		movi @t, 5
		t = umulh(a, t)
		if t ~= 0 then
			r = 13
			goto .um_done
		end
		if a ~= 3 then
			r = 14
			goto .um_done
		end

		// d == a == b
		movi @t, 0xffffffffffffffff
		t = umulh(t, t)
		movi @u, 0xfffffffffffffffe
		if t ~= u then
			r = 15
			goto .um_done
		end

		// Input in rax on x86-64 (ret0 alias), destination t0
		movi @a, 0x123456789abcdef0
		movi @b, 0xfedcba9876543210
		r := a
		t = umulh(r, b)
		movi @u, 0x121fa00ad77d7422
		if t ~= u then
			r = 16
			goto .um_done
		end
		movi @u, 0xfedcba9876543210
		if b ~= u then
			r = 17
			goto .um_done
		end

		// Input in rdx on sysv_x64 (arg2) preserved across umulh
		movi @a, 0x123456789abcdef0
		movi @d, 0xfedcba9876543210
		c = a
		t = umulh(c, d)
		movi @u, 0x121fa00ad77d7422
		if t ~= u then
			r = 18
			goto .um_done
		end
		if c ~= a then
			r = 19
			goto .um_done
		end
		movi @u, 0xfedcba9876543210
		if d ~= u then
			r = 20
			goto .um_done
		end

		// Simultaneous inputs in rax and rdx on x86-64; both preserved
		movi @a, 0x123456789abcdef0
		movi @d, 0xfedcba9876543210
		r := a
		c = d
		t = umulh(r, c)
		movi @u, 0x121fa00ad77d7422
		if t ~= u then
			r = 21
			goto .um_done
		end
		if c ~= d then
			r = 22
			goto .um_done
		end
		if r ~= a then
			r = 23
			goto .um_done
		end

		r = 0
		.um_done:
		ret
	end

_start:
	do
		let a0 @ abi.arg0, r0 @ abi.ret0
		a0 = 0
		invoke test_shifts
		if r0 ~= 0 then
			a0 := r0
			invoke fail_exit
		end
		a0 = 0
		invoke test_umulh
		if r0 ~= 0 then
			a0 := r0
			invoke fail_exit
		end
		a0 = 0
		sys_trap sys.SYS_EXIT
	end

end

emit text
_text_end:
	align 4096
_mem_end:
