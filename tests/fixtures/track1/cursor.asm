import "std/host_exe.asm" as host
import "std/ds/bytecursor.asm" as cursor

pin rt @ sysv_x64:r15, aapcs64:x28
org host.ORG_BASE
emit host.header_wx(entry=host._start, text_end=text_end, mem_end=mem_end)
emit host.start_main(entry_fn=main)

main:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, r @ abi.ret0, t0 @ abi.t0
		frame save abi.lr, locals(state: cursor.ByteCursor, out: u64, slice: cursor.Slice), align 16
			addr_stack @a0, frame.state
			addr @a1, bytes
			a2 = 8
			invoke cursor.init
			if r ~= 0 then
				r = 1
				goto .done
			end
			addr_stack @a0, frame.state
			invoke cursor.remaining
			if r ~= 8 then
				r = 20
				goto .done
			end
			addr_stack @a0, frame.state
			addr_stack @a1, frame.out
			invoke cursor.read_u8
			if r ~= 0 then
				r = 2
				goto .done
			end
			t0 = mem8[stack + frame.out]
			if t0 ~= 0x11 then
				r = 3
				goto .done
			end
			addr_stack @a0, frame.state
			invoke cursor.remaining
			if r ~= 7 then
				r = 21
				goto .done
			end
			addr_stack @a0, frame.state
			addr_stack @a1, frame.out
			invoke cursor.read_u16
			if r ~= 0 then
				r = 22
				goto .done
			end
			t0 = mem16[stack + frame.out]
			movi @a0, 0x3322
			if t0 ~= a0 then
				r = 4
				goto .done
			end
			addr_stack @a0, frame.state
			addr_stack @a1, frame.out
			invoke cursor.read_u64
			t0 = cursor.ERR_TRUNCATED
			if r ~= t0 then
				r = 5
				goto .done
			end
			addr_stack @a0, frame.state
			invoke cursor.position
			if r ~= 3 then
				r = 6
				goto .done
			end
			addr_stack @a0, frame.state
			addr_stack @a1, frame.out
			invoke cursor.read_u64
			t0 = cursor.ERR_TRUNCATED
			if r ~= t0 then
				r = 7
				goto .done
			end
			addr_stack @a0, frame.state
			addr_stack @a1, frame.out
			invoke cursor.read_u16
			if r ~= 0 then
				r = 23
				goto .done
			end
			t0 = mem16[stack + frame.out]
			movi @a0, 0x5544
			if t0 ~= a0 then
				r = 8
				goto .done
			end
			addr_stack @a0, frame.state
			addr_stack @a1, frame.out
			invoke cursor.read_u16
			if r ~= 0 then
				r = 24
				goto .done
			end
			t0 = mem16[stack + frame.out]
			movi @a0, 0x7766
			if t0 ~= a0 then
				r = 9
				goto .done
			end
			addr_stack @a0, frame.state
			addr_stack @a1, frame.out
			invoke cursor.read_u8
			if r ~= 0 then
				r = 25
				goto .done
			end
			t0 = mem8[stack + frame.out]
			if t0 ~= 0x88 then
				r = 10
				goto .done
			end
			addr_stack @a0, frame.state
			invoke cursor.remaining
			if r ~= 0 then
				r = 26
				goto .done
			end
			addr_stack @a0, frame.state
			a1 = 0
			addr_stack @a2, frame.slice
			invoke cursor.slice
			if r ~= 0 then
				r = 11
				goto .done
			end
			t0 = mem64[stack + frame.slice + cursor.Slice.len]
			if t0 ~= 0 then
				r = 12
				goto .done
			end
			addr_stack @a0, frame.state
			addr @a1, bytes
			a2 = 8
			invoke cursor.init
			if r ~= 0 then
				r = 27
				goto .done
			end
			addr_stack @a0, frame.state
			addr_stack @a1, frame.out
			invoke cursor.read_u32
			if r ~= 0 then
				r = 28
				goto .done
			end
			t0 = mem32[stack + frame.out]
			movi @a0, 0x44332211
			if t0 ~= a0 then
				r = 29
				goto .done
			end
			addr_stack @a0, frame.state
			addr @a1, bytes
			a2 = 8
			invoke cursor.init
			if r ~= 0 then
				r = 30
				goto .done
			end
			addr_stack @a0, frame.state
			addr_stack @a1, frame.out
			invoke cursor.read_u64
			if r ~= 0 then
				r = 31
				goto .done
			end
			t0 = mem64[stack + frame.out]
			movi @a0, 0x8877665544332211
			if t0 ~= a0 then
				r = 13
				goto .done
			end
			addr_stack @a0, frame.state
			addr @a1, bytes
			a2 = 8
			invoke cursor.init
			if r ~= 0 then
				r = 32
				goto .done
			end
			addr_stack @a0, frame.state
			a1 = 7
			addr_stack @a2, frame.slice
			invoke cursor.slice
			if r ~= 0 then
				r = 33
				goto .done
			end
			t0 = mem64[stack + frame.slice + cursor.Slice.len]
			if t0 ~= 7 then
				r = 34
				goto .done
			end
			t0 = mem64[stack + frame.slice + cursor.Slice.data]
			addr @a0, bytes
			if t0 ~= a0 then
				r = 35
				goto .done
			end
			addr_stack @a0, frame.state
			invoke cursor.remaining
			if r ~= 1 then
				r = 36
				goto .done
			end
			addr_stack @a0, frame.state
			addr_stack @a1, frame.out
			invoke cursor.read_u16
			t0 = cursor.ERR_TRUNCATED
			if r ~= t0 then
				r = 14
				goto .done
			end
			addr_stack @a0, frame.state
			invoke cursor.position
			if r ~= 7 then
				r = 15
				goto .done
			end
			addr_stack @a0, frame.state
			addr_stack @a1, frame.out
			invoke cursor.read_u8
			if r ~= 0 then
				r = 16
				goto .done
			end
			t0 = mem8[stack + frame.out]
			if t0 ~= 0x88 then
				r = 37
				goto .done
			end
			a0 = 0
			a1 = -1
			addr_stack @a2, frame.out
			invoke cursor.mul
			if r ~= 0 then
				r = 38
				goto .done
			end
			t0 = mem64[stack + frame.out]
			if t0 ~= 0 then
				r = 39
				goto .done
			end
			movi @a0, 0x100000000
			movi @a1, 0x100000000
			addr_stack @a2, frame.out
			invoke cursor.mul
			t0 = cursor.ERR_OVERFLOW
			if r ~= t0 then
				r = 40
				goto .done
			end
			a0 = -1
			a1 = 2
			addr_stack @a2, frame.out
			invoke cursor.mul
			t0 = cursor.ERR_OVERFLOW
			if r ~= t0 then
				r = 17
				goto .done
			end
			a0 = -1
			a1 = 1
			addr_stack @a2, frame.out
			invoke cursor.add
			t0 = cursor.ERR_OVERFLOW
			if r ~= t0 then
				r = 18
				goto .done
			end
			addr_stack @a0, frame.state
			addr @a1, bytes
			a2 = -1
			invoke cursor.init
			t0 = cursor.ERR_OVERFLOW
			if r ~= t0 then
				r = 19
				goto .done
			end
			r = 0
			.done:
		end
		ret
	end

emit cursor.text
bytes: byte 0x11, 0x22, 0x33, 0x44, 0x55, 0x66, 0x77, 0x88
align 4096
text_end:
	mem_end = text_end + 0x1000
