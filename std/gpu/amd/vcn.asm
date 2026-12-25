// VCN 3.x split queues: one progressive 64x64 H.264 High IDR, linear NV12.
// Caller owns a zeroed, page-aligned GPU mapping. Reuse only after the fence.
// IB at offset 0, message at 4096. Frame feedback is not issued for session ops.
module_version 1, 0, 0

BEGIN_SESSION = 0
PICTURE = 1
END_SESSION = 2
MESSAGE = 4096
ENC_FEEDBACK = 8192
DEC_FEEDBACK = 12288
SCALING = 16384
INPUT = 0x10000
TARGET = 0x20000
PITCH = 256
CHROMA = PITCH * 64
ENC_SESSION = 0x30000
DEC_SESSION = 0x50000
RECON = 0x70000
BITSTREAM = 0x90000
BITSTREAM_BYTES = 0x20000
SLICE = 0xb0000
DPB = 0x100000
CONTEXT = 0x200000
WORK_BYTES = 0x300000

// hydro: function encode(work: *u8, bytes: u64, gpu_va: u64, operation: u32): u32
contract encode
	inputs abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs abi.ret0
	clobbers abi.volatile_gp, flags
	stack_max 0
	stack_net 0
end

struct Decode
	operation: u32
	handle: u32
	slice_bytes: u32
end

// hydro: function decode(work: *u8, bytes: u64, gpu_va: u64, request: *const Decode): u32
contract decode
	inputs abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs abi.ret0
	clobbers abi.volatile_gp, flags
	stack_max 0
	stack_net 0
end

region text
// Returns IB bytes, or zero without writes on invalid arguments. RENCODE task
// length excludes SESSION_INFO. Relocation entries point to high/low VA pairs.
encode:
	do
		let dst @ abi.arg0, bytes @ abi.arg1, base @ abi.arg2, op @ abi.arg3
		let src @ abi.t0, tmp @ abi.t1, result @ abi.ret0
		if dst == 0 then
			goto .bad
		end
		movi @tmp, WORK_BYTES
		if bytes <u tmp then
			goto .bad
		end
		if base == 0 then
			goto .bad
		end
		tmp := base
		tmp &= 4095
		if tmp ~= 0 then
			goto .bad
		end
		movi @tmp, WORK_BYTES
		tmp += base
		if tmp <u base then
			goto .bad
		end
		if op:32 == BEGIN_SESSION then
			addr.near @src, _initialize
		else
			if op:32 == PICTURE then
				addr.near @src, _idr
			else
				if op:32 ~= END_SESSION then
					goto .bad
				end
				addr.near @src, _close
			end
		end
		bytes:32 = mem32[src + 32]
		bytes += 24
		op = 0
		while op <u bytes do
			tmp:32 = mem32[src + op]
			mem32[dst + op] = tmp:32
			op += 4
		end
		src += bytes
		op:32 = mem32[src]
		while op ~= 0 do
			op += dst
			tmp:32 = mem32[op + 4]
			tmp += base
			mem32[op + 4] = tmp:32
			tmp >>= 32
			mem32[op] = tmp:32
			src += 4
			op:32 = mem32[src]
		end
		result := bytes
		ret
		.bad:
		result = 0
		ret
	end

_initialize:
	dword 24, 1, 0x1000f, 0, ENC_SESSION, 0
	dword 20, 2, _initialize_end - _initialize - 24, 1, 0
	dword 8, 0x01000001
	dword 44, 3, 1, 64, 64, 0, 0, 0, 0, 0, 0
	dword 16, 0x200001, 0, 16
	dword 44, 0x200002, 0, 0, 0, 1, 1, 100, 11, 0, 0
	dword 28, 0x200004, 0, 0, 0, 0, 0
	// One temporal layer, constant QP 20, no rate control.
	dword 16, 4, 1, 1
	dword 16, 6, 0, 48
	dword 28, 9, 0, 0, 0, 0, 0
	dword 12, 5, 0
	dword 40, 7, 0, 0, 25, 1, 20000000, 0, 0, 0
	dword 12, 5, 0
	dword 40, 8, 20, 0, 51, 0, 1, 0, 1, 0
	dword 8, 0x01000004, 8, 0x01000005
_initialize_end:
	dword 12, 0
_close:
	dword 24, 1, 0x1000f, 0, ENC_SESSION, 0
	dword 20, 2, 28, 3, 0
	dword 8, 0x01000002
	dword 12, 0
_idr:
	dword 24, 1, 0x1000f, 0, ENC_SESSION, 0
	dword 20, 2, _idr_end - _idr - 24, 2, 1
	// Annex B SPS/PPS, then slice instructions: copy, first_mb, copy, QP, copy.
	dword 32, 10, 2, 13, 1, 0x6764000b, 0xac54c426, 0x40000000
	dword 24, 10, 3, 8, 1, 0x68ce3c80
	dword 200, 11, 0x65000000, 0x11040000, 0xe0000000
	fill 13 * 4, 0
	dword 1, 8, 0x20000, 0, 1, 21, 0x20001, 0, 1, 3
	fill 22 * 4, 0
	dword 52, 15, 2, BITSTREAM_BYTES
_planes:
	dword 0, INPUT, 0, INPUT + CHROMA, PITCH, 128, 0, 0xffffffff, 0
	dword 80, 0x200003, 0, 0, 0, 0, 0, 0, 0, 0xffffffff, 0, 0, 0, 0, 0xffffffff, 0, 0, 0, 0, 1
	dword 1168, 17
_reconstructed:
	dword 0, RECON, 0, PITCH, PITCH, 2, 0, CHROMA, 24576, 40960
	fill 280 * 4, 0
	dword 28, 18, 0
_stream:
	dword 0, BITSTREAM, BITSTREAM_BYTES, 0
	dword 28, 21, 0
_feedback:
	dword 0, ENC_FEEDBACK, 16, 40
	dword 20, 16, 0, 0, 0
	dword 36, 12, 0, 0, 0, 0, 0, 0, 0
	dword 24, 13, 0, 0, 0, 0
	dword 8, 0x01000006, 8, 0x01000003
_idr_end:
	dword 12, _planes - _idr, _planes - _idr + 8, _reconstructed - _idr, _stream - _idr, _feedback - _idr, 0

	// GPCOM internal register addresses (Linux vcn_v3_0.c), not MMIO offsets.
	// SLICE holds an Annex B IDR without SPS/PPS, padded with zeros to 128-byte alignment.
	// Initialize SCALING with 224 bytes of 16 and DEC_FEEDBACK with a 44-byte header.
decode:
	do
		let dst @ abi.arg0, bytes @ abi.arg1, base @ abi.arg2, op @ abi.arg3
		let src @ abi.t0, tmp @ abi.t1, result @ abi.ret0
		if dst == 0 then
			goto .bad
		end
		movi @tmp, WORK_BYTES
		if bytes <u tmp then
			goto .bad
		end
		if base == 0 then
			goto .bad
		end
		tmp := base
		tmp &= 4095
		if tmp ~= 0 then
			goto .bad
		end
		movi @tmp, WORK_BYTES
		tmp += base
		if tmp <u base then
			goto .bad
		end
		if op == 0 then
			goto .bad
		end
		tmp:32 = mem32[op + Decode.handle]
		if tmp == 0 then
			goto .bad
		end
		tmp:32 = mem32[op + Decode.operation]
		if tmp == BEGIN_SESSION then
			addr.near @src, _create
		else
			if tmp == PICTURE then
				bytes:32 = mem32[op + Decode.slice_bytes]
				if bytes == 0 then
					goto .bad
				end
				movi @tmp, BITSTREAM_BYTES
				if bytes >u tmp then
					goto .bad
				end
				addr.near @src, _decode
			else
				if tmp ~= END_SESSION then
					goto .bad
				end
				addr.near @src, _destroy
			end
		end
		bytes:32 = mem32[src + 4]
		movi @tmp, MESSAGE
		dst += tmp
		while bytes ~= 0 do
			bytes -= 4
			tmp:32 = mem32[src + bytes]
			mem32[dst + bytes] = tmp:32
		end
		tmp:32 = mem32[op + Decode.handle]
		mem32[dst + 16] = tmp:32
		tmp:32 = mem32[op + Decode.operation]
		bytes = 48
		if tmp == PICTURE then
			tmp:32 = mem32[op + Decode.slice_bytes]
			tmp += 127
			tmp >>= 7
			tmp <<= 7
			mem32[dst + 72] = tmp:32
			bytes = 192
		end
		movi @tmp, MESSAGE
		dst -= tmp
		addr.near @src, _commands
		op = 0
		while op <u bytes do
			tmp = 0x10
			mem32[dst] = tmp:32
			tmp:32 = mem32[src]
			tmp += base
			mem32[dst + 4] = tmp:32
			tmp >>= 32
			mem32[dst + 12] = tmp:32
			tmp = 0x11
			mem32[dst + 8] = tmp:32
			tmp = 0xf
			mem32[dst + 16] = tmp:32
			tmp:32 = mem32[src + 4]
			tmp <<= 1
			mem32[dst + 20] = tmp:32
			src += 8
			dst += 24
			op += 24
		end
		if bytes == 192 then
			tmp = 0x26d
			mem32[dst] = tmp:32
			tmp = 1
			mem32[dst + 4] = tmp:32
			dst += 8
			op += 8
			bytes = 256
		else
			bytes = 64
		end
		while op <u bytes do
			tmp = 0x29
			mem32[dst] = tmp:32
			tmp = 0
			mem32[dst + 4] = tmp:32
			dst += 8
			op += 8
		end
		result := bytes
		ret
		.bad:
		result = 0
		ret
	end
_commands:
	dword DEC_SESSION, 5, MESSAGE, 0, DPB, 1, TARGET, 2
	dword DEC_FEEDBACK, 3, SLICE, 0x100, SCALING, 0x204, CONTEXT, 0x206
_create:
	dword 40, 56, 1, 0, 1, 0, 1, 40, 16, 0, 7, 0, 64, 64
_destroy:
	dword 40, 24, 0, 2, 1, 0
_decode:
	dword 40, 0x548, 2, 1, 1, 1, 2, 56, 180, 0, 6, 236, 1116, 0
	dword 7, 0, 64, 64, 0, CONTEXT - DPB, 24576, 0, 0, WORK_BYTES - CONTEXT, 0x20000
	fill 14 * 4, 0
	dword PITCH, 128, 0, 0, 0, 0, 1, 0, 0, 0, 0, CHROMA, CHROMA
	fill 7 * 4, 0
	assert $ - _decode == 236
	// AVC High, frame-only, deblocking, 5-bit frame number and POC.
	dword 2, 11, 0x85, 8, 0x01000001, 0x020100, 0, 0, 0
	fill 224, 16
	fill 53 * 4, 0
	fill 16, 255
	fill 628, 0
	assert $ - _decode == 0x548
end
