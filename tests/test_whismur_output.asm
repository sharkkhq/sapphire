import "std/abi/linux.asm" as sys
import "std/elf64_exe.asm" as elf
import "std/atomic.asm" as atom
import "std/audio/types.asm" as at
import "std/audio/stream.hydro" as stream
import "std/audio/whismur_output.hydro" as output

org 0x400000
emit elf.wx(entry=_start, text_end=_text_end, mem_end=_mem_end)

_start:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, result @ abi.ret0
		let state @ abi.s0, source @ abi.s1, block @ abi.s2, stage @ abi.s3
		let actual @ abi.t0, expected @ abi.t1
		addr.near @state, ring
		addr.near @source, samples
		addr.near @block, destination
		stage = 1
		a0 = state
		addr.near @a1, storage
		a2 = 4
		addr.near @a3, bad_stride
		invoke output.init
		if result == 0 then
			goto .fail
		end
		stage = 2
		a0 = state
		addr.near @a1, storage
		a2 = 4
		addr.near @a3, stereo
		invoke output.init
		if result ~= 0 then
			goto .fail
		end
		stage = 3
		a0 = state
		a1 = source
		a2 = 3
		invoke output.publish
		if result ~= 3 then
			goto .fail
		end
		// One free frame must not admit a two-frame block.
		stage = 4
		a0 = state
		a1 = source
		a2 = 2
		invoke output.publish
		if result ~= 0 then
			goto .fail
		end
		stage = 5
		a0 = state
		a1 = block
		a2 = 2
		invoke output.consume
		if result ~= 2 then
			goto .fail
		end
		actual = mem64[state + at.PcmRing.underruns]
		if actual ~= 0 then
			goto .fail
		end
		// Wrap both cursors and check all channels in FIFO order.
		stage = 6
		a0 = state
		a1 = source
		a2 = 3
		invoke output.publish
		if result ~= 3 then
			goto .fail
		end
		stage = 7
		actual = -1
		mem64[block + 32] = actual
		mem64[block + 40] = actual
		a0 = state
		a1 = block
		a2 = 5
		invoke output.consume
		if result ~= 4 then
			goto .fail
		end
		actual = mem64[block]
		expected = mem64[source + 16]
		if actual ~= expected then
			goto .fail
		end
		a2 = 0
		a1 = block
		a1 += 8
		while a2 <u 24 do
			actual = mem64[a1 + a2]
			expected = mem64[source + a2]
			if actual ~= expected then
				goto .fail
			end
			a2 += 8
		end
		stage = 8
		actual = mem64[block + 32]
		if actual ~= 0 then
			goto .fail
		end
		actual = mem64[block + 40]
		expected = -1
		if actual ~= expected then
			goto .fail
		end
		actual = mem64[state + at.PcmRing.underruns]
		if actual ~= 1 then
			goto .fail
		end
		stage = 9
		a0 = state
		a1 = block
		a2 = 0
		invoke output.consume
		a0 = state
		a1 = block
		a2 = 2
		invoke output.consume
		if result ~= 0 then
			goto .fail
		end
		actual = mem64[block]
		expected = mem64[block + 8]
		actual |= expected
		if actual ~= 0 then
			goto .fail
		end
		actual = mem64[state + at.PcmRing.underruns]
		if actual ~= 2 then
			goto .fail
		end
		stage = 10
		a0 = state
		addr.near @a1, storage
		a2 = 2
		addr.near @a3, mono_i16
		invoke stream.pcm_ring_init
		if result ~= 0 then
			goto .fail
		end
		a0 = state
		a1 = source
		a2 = 1
		invoke output.publish
		if result ~= 0 then
			goto .fail
		end
		actual = -1
		mem64[block] = actual
		a0 = state
		a1 = block
		a2 = 1
		invoke output.consume
		actual = mem64[block]
		actual += 1
		if actual ~= 0 then
			goto .fail
		end
		stage = 0
		.fail:
		a0 = stage
		sys_trap sys.SYS_EXIT
	end

emit atom.text
emit stream.text
emit output.text
align 8
mono_i16:
	dword 48000, 1, at.SampleFormat.I16, 0, 2, 0
bad_stride:
	dword 48000, 2, at.SampleFormat.F32, 0, 4, 0
stereo:
	dword 48000, 2, at.SampleFormat.F32, 0, 8, 0
samples:
	dword 0x3f800000, 0xbf800000, 0x3f000000, 0xbf000000, 0x80000000, 0x3e800000
_text_end:
region data_area, nobits, align=0x1000
ring: reserve u8[at.PcmRing.SIZE]
storage: reserve u8[32]
destination: reserve u8[48]
_mem_end:
end
emit data_area
