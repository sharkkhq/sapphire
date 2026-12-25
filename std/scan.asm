// std/scan.asm — Layer 1: Freestanding Scalar & SIMD Byte/Substring/Teddy Prefilter Scanners
// Specification: docs/simd-spec.md (strict [ptr, ptr+len) bounds — zero over-read even with guard pages)
// Dependencies: none (genuinely freestanding, 0 bytes emitted on import, pin-safe, 6-ABI)
// Regions:
//   rodata     — 256-byte byte-frequency table for rare-byte needle selection
//   text       — GP-only scalar routines + needle/Teddy builders (zero FP/SIMD, --no-simd safe)
//   text_simd  — requires=asimd (AArch64 NEON: find_byte{1,2,3}, find_mem, teddy_{1,2}mask)
//                requires=sse2  (x86-64 SSE2: find_byte{1,2,3}, find_mem)
//   text_sse41 — requires=sse41 (x86-64 only: teddy_{1,2}mask_sse41 via pshufb)
//   text_avx2  — requires=avx2  (x86-64 only: 32B/128B AVX2 find_byte{1,2,3}, find_mem, teddy_{1,2}mask)

module_version 1, 0, 0

// ============================================================================
// Layer 0: Shared Caller-Owned Struct Layouts (0 bytes emitted)
// ============================================================================

// Precomputed substring needle descriptor with two rarest byte offsets (24 bytes)
struct MemNeedle, layout=c
	ptr:       u64   // +0  pointer to needle bytes
	len:       u64   // +8  needle byte length
	rare1_off: u32   // +16 rarest byte offset in needle (0 .. len-1)
	rare2_off: u32   // +20 second rarest byte offset in needle (0 .. len-1)
end
assert MemNeedle.SIZE == 24
assert MemNeedle.ptr == 0
assert MemNeedle.len == 8
assert MemNeedle.rare1_off == 16
assert MemNeedle.rare2_off == 20

// Slim Teddy 8-bucket nibble-mask table (64 bytes, 1 cache line)
// Bucket b in 0..7 occupies bit (1 << b) in lo0/hi0 (byte 0) and lo1/hi1 (byte 1).
struct TeddyTable, layout=c
	lo0: u8[16]      // +0   byte-0 low-nibble bucket masks
	hi0: u8[16]      // +16  byte-0 high-nibble bucket masks
	lo1: u8[16]      // +32  byte-1 low-nibble bucket masks
	hi1: u8[16]      // +48  byte-1 high-nibble bucket masks
end
assert TeddyTable.SIZE == 64
assert TeddyTable.lo0 == 0
assert TeddyTable.hi0 == 16
assert TeddyTable.lo1 == 32
assert TeddyTable.hi1 == 48

// ============================================================================
// Contracts — Layer 1 GP-Only Scalar & Builders (Portable 6-ABI)
// ============================================================================

// hydro: function mem_needle_init(out: *MemNeedle, ptr: *const u8, len: usize)
contract mem_needle_init
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   none
	clobbers  abi.volatile_gp, flags
	stack_net 0
end

// hydro: function teddy_init(tbl: *TeddyTable)
contract teddy_init
	inputs    abi.arg0
	outputs   none
	clobbers  abi.arg0, abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

// hydro: function teddy_add(tbl: *TeddyTable, bucket: u64, b0: u8, b1: u8)
contract teddy_add
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   none
	clobbers  abi.volatile_gp, flags
	stack_max 0
	stack_net 0
end

// hydro: function find_byte_scalar(ptr: *const u8, len: usize, b0: u8): (usize, bool)
contract find_byte_scalar
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0, abi.ret1
	clobbers  abi.volatile_gp, flags
	stack_max 0
	stack_net 0
end

// hydro: function find_byte2_scalar(ptr: *const u8, len: usize, b0: u8, b1: u8): (usize, bool)
contract find_byte2_scalar
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   abi.ret0, abi.ret1
	clobbers  abi.volatile_gp, flags
	stack_max 0
	stack_net 0
end

// hydro: function find_byte3_scalar(ptr: *const u8, len: usize, packed_b012: u32): (usize, bool)
contract find_byte3_scalar
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0, abi.ret1
	clobbers  abi.volatile_gp, flags
	stack_net 0
end

// hydro: function find_mem_scalar(hay: *const u8, hay_len: usize, nd: *const MemNeedle): (usize, bool)
contract find_mem_scalar
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0, abi.ret1
	clobbers  abi.volatile_gp, flags
	stack_net 0
end

// hydro: function find_mem_raw_scalar(hay: *const u8, hay_len: usize, needle: *const u8, needle_len: usize): (usize, bool)
contract find_mem_raw_scalar
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   abi.ret0, abi.ret1
	clobbers  abi.volatile_gp, flags
	stack_net 0
end

// hydro: function teddy_1mask_scalar(hay: *const u8, hay_len: usize, tbl: *const TeddyTable): (usize, u64)
contract teddy_1mask_scalar
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0, abi.ret1
	clobbers  abi.volatile_gp, flags
	stack_net 0
end

// hydro: function teddy_2mask_scalar(hay: *const u8, hay_len: usize, tbl: *const TeddyTable): (usize, u64)
contract teddy_2mask_scalar
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0, abi.ret1
	clobbers  abi.volatile_gp, flags
	stack_net 0
end

// hydro: function scan_json_str(ptr: *const u8, len: usize): usize
contract scan_json_str
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 0
	stack_net 0
end

// hydro: function skip_json_ws(ptr: *const u8, len: usize): usize
contract skip_json_ws
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 0
	stack_net 0
end

// hydro: function scan_json_str_u16(ptr: *const u16, len: usize): usize
contract scan_json_str_u16
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 0
	stack_net 0
end

// hydro: function is_ascii_scalar(ptr: *const u8, len: usize): bool
contract is_ascii_scalar
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 0
	stack_net 0
end

// hydro: function scan_json_escape_scalar(ptr: *const u8, len: usize): usize
contract scan_json_escape_scalar
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 0
	stack_net 0
end

// hydro: function scan_ident_ascii(ptr: *const u8, len: usize): usize
contract scan_ident_ascii
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 0
	stack_net 0
end

// hydro: function scan_bare_key(ptr: *const u8, len: usize): usize
contract scan_bare_key
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 0
	stack_net 0
end

// hydro: function scan_toml_str(ptr: *const u8, len: usize): usize
contract scan_toml_str
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 0
	stack_net 0
end

// hydro: function scan_lit_str(ptr: *const u8, len: usize): usize
contract scan_lit_str
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 0
	stack_net 0
end

// hydro: function copy_escape_quoted(dst: *u8, dst_cap: usize, src: *const u8, src_len: usize): (usize, bool)
contract copy_escape_quoted
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   abi.ret0, abi.ret1
	clobbers  abi.volatile_gp, flags
	stack_max 64
	stack_net 0
end

// ============================================================================
// Contracts — Layer 1 SIMD (AArch64 ASIMD / x86-64 SSE2 + SSE4.1 + AVX2)
// ============================================================================

if_arch aarch64
	// hydro: function find_byte(ptr: *const u8, len: usize, b0: u8): (usize, bool)
	contract find_byte
		inputs    x0, x1, x2
		outputs   x0, x1
		clobbers  x2..x7, v0..v6, flags
		stack_max 0
		stack_net 0
	end
	// hydro: function find_byte2(ptr: *const u8, len: usize, b0: u8, b1: u8): (usize, bool)
	contract find_byte2
		inputs    x0, x1, x2, x3
		outputs   x0, x1
		clobbers  x2..x7, v0..v7, flags
		stack_max 0
		stack_net 0
	end
	// hydro: function find_byte3(ptr: *const u8, len: usize, packed_b012: u32): (usize, bool)
	contract find_byte3
		inputs    x0, x1, x2
		outputs   x0, x1
		clobbers  x2..x9, v0..v7, flags
		stack_max 0
		stack_net 0
	end
	// hydro: function find_mem(hay: *const u8, hay_len: usize, nd: *const MemNeedle): (usize, bool)
	contract find_mem
		inputs    x0, x1, x2
		outputs   x0, x1
		clobbers  x2..x15, v0..v7, flags
		stack_max 0
		stack_net 0
	end
	// hydro: function find_mem_raw(hay: *const u8, hay_len: usize, needle: *const u8, needle_len: usize): (usize, bool)
	contract find_mem_raw
		inputs    x0, x1, x2, x3
		outputs   x0, x1
		clobbers  x2..x15, v0..v7, flags
		stack_max 32
		stack_net 0
	end
	// hydro: function teddy_1mask(hay: *const u8, hay_len: usize, tbl: *const TeddyTable): (usize, u64)
	contract teddy_1mask
		inputs    x0, x1, x2
		outputs   x0, x1
		clobbers  x2..x9, v0..v7, flags
		stack_max 0
		stack_net 0
	end
	// hydro: function teddy_2mask(hay: *const u8, hay_len: usize, tbl: *const TeddyTable): (usize, u64)
	contract teddy_2mask
		inputs    x0, x1, x2
		outputs   x0, x1
		clobbers  x2..x11, v0..v7, v16..v21, flags
		stack_max 0
		stack_net 0
	end
	// hydro: function is_ascii(ptr: *const u8, len: usize): bool
	contract is_ascii
		inputs    x0, x1
		outputs   x0
		clobbers  x2..x7, v0..v7, flags
		stack_max 0
		stack_net 0
	end
	// hydro: function scan_json_escape_simd(ptr: *const u8, len: usize): usize
	contract scan_json_escape_simd
		inputs    x0, x1
		outputs   x0
		clobbers  x2..x7, v0..v6, flags
		stack_max 0
		stack_net 0
	end
	// hydro: function scan_json_str_simd(ptr: *const u8, len: usize): usize
	contract scan_json_str_simd
		inputs    x0, x1
		outputs   x0
		clobbers  x2..x7, v0..v6, flags
		stack_max 0
		stack_net 0
	end
	// hydro: function skip_json_ws_simd(ptr: *const u8, len: usize): usize
	contract skip_json_ws_simd
		inputs    x0, x1
		outputs   x0
		clobbers  x2..x7, v0..v6, flags
		stack_max 0
		stack_net 0
	end
	// hydro: function scan_json_str_u16_simd(ptr: *const u16, len: usize): usize
	contract scan_json_str_u16_simd
		inputs    x0, x1
		outputs   x0
		clobbers  x2..x7, v0..v7, flags
		stack_max 0
		stack_net 0
	end
	// hydro: function scan_bare_key_simd(ptr: *const u8, len: usize): usize
	contract scan_bare_key_simd
		inputs    x0, x1
		outputs   x0
		clobbers  x2..x7, v0..v7, v16..v17, flags
		stack_max 0
		stack_net 0
	end
	// hydro: function scan_toml_str_simd(ptr: *const u8, len: usize): usize
	contract scan_toml_str_simd
		inputs    x0, x1
		outputs   x0
		clobbers  x2..x7, v0..v7, flags
		stack_max 0
		stack_net 0
	end
	// hydro: function scan_lit_str_simd(ptr: *const u8, len: usize): usize
	contract scan_lit_str_simd
		inputs    x0, x1
		outputs   x0
		clobbers  x2..x7, v0..v7, flags
		stack_max 0
		stack_net 0
	end
	// hydro: function copy_escape_quoted_simd(dst: *u8, dst_cap: usize, src: *const u8, src_len: usize): (usize, bool)
	contract copy_escape_quoted_simd
		inputs    x0, x1, x2, x3
		outputs   x0, x1
		clobbers  x2..x11, v0..v7, flags
		stack_max 0
		stack_net 0
	end
elseif_arch x86_64
	if_abi win64_x64
		contract _find_byte_sysv
			inputs    rdi, rsi, rdx
			outputs   rax, rdx
			clobbers  rcx, r8..r11, xmm0..xmm5, flags
			stack_max 0
			stack_net 0
		end
		contract _find_byte2_sysv
			inputs    rdi, rsi, rdx, rcx
			outputs   rax, rdx
			clobbers  rcx, r8..r11, xmm0..xmm5, flags
			stack_max 0
			stack_net 0
		end
		contract _find_byte3_sysv
			inputs    rdi, rsi, rdx
			outputs   rax, rdx
			clobbers  rcx, r8..r11, xmm0..xmm5, flags
			stack_max 0
			stack_net 0
		end
		contract _find_mem_sysv
			inputs    rdi, rsi, rdx
			outputs   rax, rdx
			clobbers  rcx, rsi, rdi, r8..r11, xmm0..xmm5, flags
			stack_max 24
			stack_net 0
		end
		contract _find_mem_raw_sysv
			inputs    rdi, rsi, rdx, rcx
			outputs   rax, rdx
			clobbers  rcx, rsi, rdi, r8..r11, xmm0..xmm5, flags
			stack_max 56
			stack_net 0
		end
		contract _teddy_1mask_sse41_sysv
			inputs    rdi, rsi, rdx
			outputs   rax, rdx
			clobbers  rcx, r8..r11, xmm0..xmm5, flags
			stack_max 0
			stack_net 0
		end
		contract _teddy_2mask_sse41_sysv
			inputs    rdi, rsi, rdx
			outputs   rax, rdx
			clobbers  rcx, r8..r11, xmm0..xmm8, flags
			stack_max 0
			stack_net 0
		end
		contract _find_byte_avx2_sysv
			inputs    rdi, rsi, rdx
			outputs   rax, rdx
			clobbers  rcx, r8..r11, ymm0..ymm5, flags
			stack_max 0
			stack_net 0
		end
		contract _find_byte2_avx2_sysv
			inputs    rdi, rsi, rdx, rcx
			outputs   rax, rdx
			clobbers  rcx, r8..r11, ymm0..ymm5, flags
			stack_max 0
			stack_net 0
		end
		contract _find_byte3_avx2_sysv
			inputs    rdi, rsi, rdx
			outputs   rax, rdx
			clobbers  rcx, r8..r11, ymm0..ymm5, flags
			stack_max 0
			stack_net 0
		end
		contract _find_mem_avx2_sysv
			inputs    rdi, rsi, rdx
			outputs   rax, rdx
			clobbers  rcx, rsi, rdi, r8..r11, ymm0..ymm5, flags
			stack_max 24
			stack_net 0
		end
		contract _find_mem_raw_avx2_sysv
			inputs    rdi, rsi, rdx, rcx
			outputs   rax, rdx
			clobbers  rcx, rsi, rdi, r8..r11, ymm0..ymm5, flags
			stack_max 56
			stack_net 0
		end
		contract _teddy_1mask_avx2_sysv
			inputs    rdi, rsi, rdx
			outputs   rax, rdx
			clobbers  rcx, r8..r11, ymm0..ymm5, flags
			stack_max 0
			stack_net 0
		end
		contract _teddy_2mask_avx2_sysv
			inputs    rdi, rsi, rdx
			outputs   rax, rdx
			clobbers  rcx, r8..r11, ymm0..ymm8, flags
			stack_max 0
			stack_net 0
		end
		contract _is_ascii_sysv
			inputs    rdi, rsi
			outputs   rax
			clobbers  rcx, r8, xmm0..xmm5, flags
			stack_max 0
			stack_net 0
		end
		contract _is_ascii_avx2_sysv
			inputs    rdi, rsi
			outputs   rax
			clobbers  rcx, r8, ymm0..ymm5, flags
			stack_max 0
			stack_net 0
		end
		contract _scan_json_str_simd_sysv
			inputs    rdi, rsi
			outputs   rax
			clobbers  rcx, r8, xmm0..xmm5, flags
			stack_max 0
			stack_net 0
		end
		contract _skip_json_ws_simd_sysv
			inputs    rdi, rsi
			outputs   rax
			clobbers  rcx, r8, xmm0..xmm5, flags
			stack_max 0
			stack_net 0
		end
		contract _scan_json_str_avx2_sysv
			inputs    rdi, rsi
			outputs   rax
			clobbers  rcx, r8, ymm0..ymm5, flags
			stack_max 0
			stack_net 0
		end
		contract _skip_json_ws_avx2_sysv
			inputs    rdi, rsi
			outputs   rax
			clobbers  rcx, r8, ymm0..ymm5, flags
			stack_max 0
			stack_net 0
		end
		contract _scan_json_str_u16_simd_sysv
			inputs    rdi, rsi
			outputs   rax
			clobbers  rcx, r8, xmm0..xmm5, flags
			stack_max 0
			stack_net 0
		end
		contract _scan_json_str_u16_avx2_sysv
			inputs    rdi, rsi
			outputs   rax
			clobbers  rcx, r8, ymm0..ymm5, flags
			stack_max 0
			stack_net 0
		end
		contract _scan_bare_key_simd_sysv
			inputs    rdi, rsi
			outputs   rax
			clobbers  rcx, r8, r9, xmm0..xmm5, flags
			stack_max 0
			stack_net 0
		end
		contract _scan_bare_key_avx2_sysv
			inputs    rdi, rsi
			outputs   rax
			clobbers  rcx, r8, r9, ymm0..ymm5, flags
			stack_max 0
			stack_net 0
		end
		contract _scan_toml_str_simd_sysv
			inputs    rdi, rsi
			outputs   rax
			clobbers  rcx, r8, xmm0..xmm5, flags
			stack_max 0
			stack_net 0
		end
		contract _scan_toml_str_avx2_sysv
			inputs    rdi, rsi
			outputs   rax
			clobbers  rcx, r8, ymm0..ymm5, flags
			stack_max 0
			stack_net 0
		end
		contract _scan_lit_str_simd_sysv
			inputs    rdi, rsi
			outputs   rax
			clobbers  rcx, r8, xmm0..xmm5, flags
			stack_max 0
			stack_net 0
		end
		contract _scan_lit_str_avx2_sysv
			inputs    rdi, rsi
			outputs   rax
			clobbers  rcx, r8, ymm0..ymm5, flags
			stack_max 0
			stack_net 0
		end
		contract _copy_escape_quoted_simd_sysv
			inputs    rdi, rsi, rdx, rcx
			outputs   rax, rdx
			clobbers  rdi, rsi, rcx, r8..r11, xmm0..xmm5, flags
			stack_max 0
			stack_net 0
		end
		contract _copy_escape_quoted_avx2_sysv
			inputs    rdi, rsi, rdx, rcx
			outputs   rax, rdx
			clobbers  rdi, rsi, rcx, r8..r11, ymm0..ymm5, flags
			stack_max 0
			stack_net 0
		end
		contract find_byte
			inputs    rcx, rdx, r8
			outputs   rax, rdx
			clobbers  rcx, r8..r11, xmm0..xmm5, flags
			stack_max 40
			stack_net 0
		end
		contract find_byte2
			inputs    rcx, rdx, r8, r9
			outputs   rax, rdx
			clobbers  rcx, r8..r11, xmm0..xmm5, flags
			stack_max 40
			stack_net 0
		end
		contract find_byte3
			inputs    rcx, rdx, r8
			outputs   rax, rdx
			clobbers  rcx, r8..r11, xmm0..xmm5, flags
			stack_max 40
			stack_net 0
		end
		contract find_mem
			inputs    rcx, rdx, r8
			outputs   rax, rdx
			clobbers  rcx, r8..r11, xmm0..xmm5, flags
			stack_max 64
			stack_net 0
		end
		contract find_mem_raw
			inputs    rcx, rdx, r8, r9
			outputs   rax, rdx
			clobbers  rcx, r8..r11, xmm0..xmm5, flags
			stack_max 96
			stack_net 0
		end
		contract teddy_1mask_sse41
			inputs    rcx, rdx, r8
			outputs   rax, rdx
			clobbers  rcx, r8..r11, xmm0..xmm5, flags
			stack_max 40
			stack_net 0
		end
		contract teddy_2mask_sse41
			inputs    rcx, rdx, r8
			outputs   rax, rdx
			clobbers  rcx, r8..r11, xmm0..xmm5, flags
			stack_max 80
			stack_net 0
		end
		contract find_byte_avx2
			inputs    rcx, rdx, r8
			outputs   rax, rdx
			clobbers  rcx, r8..r11, ymm0..ymm5, flags
			stack_max 40
			stack_net 0
		end
		contract find_byte2_avx2
			inputs    rcx, rdx, r8, r9
			outputs   rax, rdx
			clobbers  rcx, r8..r11, ymm0..ymm5, flags
			stack_max 40
			stack_net 0
		end
		contract find_byte3_avx2
			inputs    rcx, rdx, r8
			outputs   rax, rdx
			clobbers  rcx, r8..r11, ymm0..ymm5, flags
			stack_max 40
			stack_net 0
		end
		contract find_mem_avx2
			inputs    rcx, rdx, r8
			outputs   rax, rdx
			clobbers  rcx, r8..r11, ymm0..ymm5, flags
			stack_max 64
			stack_net 0
		end
		contract find_mem_raw_avx2
			inputs    rcx, rdx, r8, r9
			outputs   rax, rdx
			clobbers  rcx, r8..r11, ymm0..ymm5, flags
			stack_max 96
			stack_net 0
		end
		contract teddy_1mask_avx2
			inputs    rcx, rdx, r8
			outputs   rax, rdx
			clobbers  rcx, r8..r11, ymm0..ymm5, flags
			stack_max 40
			stack_net 0
		end
		contract teddy_2mask_avx2
			inputs    rcx, rdx, r8
			outputs   rax, rdx
			clobbers  rcx, r8..r11, ymm0..ymm5, flags
			stack_max 80
			stack_net 0
		end
		contract is_ascii
			inputs    rcx, rdx
			outputs   rax
			clobbers  rcx, r8, xmm0..xmm5, flags
			stack_max 40
			stack_net 0
		end
		contract is_ascii_avx2
			inputs    rcx, rdx
			outputs   rax
			clobbers  rcx, r8, ymm0..ymm5, flags
			stack_max 40
			stack_net 0
		end
		contract scan_json_escape_simd
			inputs    rcx, rdx
			outputs   rax
			clobbers  rcx, r8, xmm0..xmm5, flags
			stack_max 40
			stack_net 0
		end
		contract scan_json_escape_avx2
			inputs    rcx, rdx
			outputs   rax
			clobbers  rcx, r8, ymm0..ymm5, flags
			stack_max 40
			stack_net 0
		end
		contract scan_json_str_simd
			inputs    rcx, rdx
			outputs   rax
			clobbers  rcx, r8, xmm0..xmm5, flags
			stack_max 40
			stack_net 0
		end
		contract skip_json_ws_simd
			inputs    rcx, rdx
			outputs   rax
			clobbers  rcx, r8, xmm0..xmm5, flags
			stack_max 40
			stack_net 0
		end
		contract scan_json_str_avx2
			inputs    rcx, rdx
			outputs   rax
			clobbers  rcx, r8, ymm0..ymm5, flags
			stack_max 40
			stack_net 0
		end
		contract skip_json_ws_avx2
			inputs    rcx, rdx
			outputs   rax
			clobbers  rcx, r8, ymm0..ymm5, flags
			stack_max 40
			stack_net 0
		end
		contract scan_json_str_u16_simd
			inputs    rcx, rdx
			outputs   rax
			clobbers  rcx, r8, xmm0..xmm5, flags
			stack_max 40
			stack_net 0
		end
		contract scan_json_str_u16_avx2
			inputs    rcx, rdx
			outputs   rax
			clobbers  rcx, r8, ymm0..ymm5, flags
			stack_max 40
			stack_net 0
		end
		contract scan_bare_key_simd
			inputs    rcx, rdx
			outputs   rax
			clobbers  rcx, r8, r9, xmm0..xmm5, flags
			stack_max 40
			stack_net 0
		end
		contract scan_bare_key_avx2
			inputs    rcx, rdx
			outputs   rax
			clobbers  rcx, r8, r9, ymm0..ymm5, flags
			stack_max 40
			stack_net 0
		end
		contract scan_toml_str_simd
			inputs    rcx, rdx
			outputs   rax
			clobbers  rcx, r8, xmm0..xmm5, flags
			stack_max 40
			stack_net 0
		end
		contract scan_toml_str_avx2
			inputs    rcx, rdx
			outputs   rax
			clobbers  rcx, r8, ymm0..ymm5, flags
			stack_max 40
			stack_net 0
		end
		contract scan_lit_str_simd
			inputs    rcx, rdx
			outputs   rax
			clobbers  rcx, r8, xmm0..xmm5, flags
			stack_max 40
			stack_net 0
		end
		contract scan_lit_str_avx2
			inputs    rcx, rdx
			outputs   rax
			clobbers  rcx, r8, ymm0..ymm5, flags
			stack_max 40
			stack_net 0
		end
		contract copy_escape_quoted_simd
			inputs    rcx, rdx, r8, r9
			outputs   rax, rdx
			clobbers  rcx, r8..r11, xmm0..xmm5, flags
			stack_max 40
			stack_net 0
		end
		contract copy_escape_quoted_avx2
			inputs    rcx, rdx, r8, r9
			outputs   rax, rdx
			clobbers  rcx, r8..r11, ymm0..ymm5, flags
			stack_max 40
			stack_net 0
		end
	else
		// hydro: function find_byte(ptr: *const u8, len: usize, b0: u8): (usize, bool)
		contract find_byte
			inputs    rdi, rsi, rdx
			outputs   rax, rdx
			clobbers  rcx, r8..r11, xmm0..xmm5, flags
			stack_max 0
			stack_net 0
		end
		// hydro: function find_byte2(ptr: *const u8, len: usize, b0: u8, b1: u8): (usize, bool)
		contract find_byte2
			inputs    rdi, rsi, rdx, rcx
			outputs   rax, rdx
			clobbers  rcx, r8..r11, xmm0..xmm5, flags
			stack_max 0
			stack_net 0
		end
		// hydro: function find_byte3(ptr: *const u8, len: usize, packed_b012: u32): (usize, bool)
		contract find_byte3
			inputs    rdi, rsi, rdx
			outputs   rax, rdx
			clobbers  rcx, r8..r11, xmm0..xmm5, flags
			stack_max 0
			stack_net 0
		end
		// hydro: function find_mem(hay: *const u8, hay_len: usize, nd: *const MemNeedle): (usize, bool)
		contract find_mem
			inputs    rdi, rsi, rdx
			outputs   rax, rdx
			clobbers  rcx, rsi, rdi, r8..r11, xmm0..xmm5, flags
			stack_max 24
			stack_net 0
		end
		// hydro: function find_mem_raw(hay: *const u8, hay_len: usize, needle: *const u8, needle_len: usize): (usize, bool)
		contract find_mem_raw
			inputs    rdi, rsi, rdx, rcx
			outputs   rax, rdx
			clobbers  rcx, rsi, rdi, r8..r11, xmm0..xmm5, flags
			stack_max 56
			stack_net 0
		end
		// hydro: function teddy_1mask_sse41(hay: *const u8, hay_len: usize, tbl: *const TeddyTable): (usize, u64)
		contract teddy_1mask_sse41
			inputs    rdi, rsi, rdx
			outputs   rax, rdx
			clobbers  rcx, r8..r11, xmm0..xmm5, flags
			stack_max 0
			stack_net 0
		end
		// hydro: function teddy_2mask_sse41(hay: *const u8, hay_len: usize, tbl: *const TeddyTable): (usize, u64)
		contract teddy_2mask_sse41
			inputs    rdi, rsi, rdx
			outputs   rax, rdx
			clobbers  rcx, r8..r11, xmm0..xmm8, flags
			stack_max 0
			stack_net 0
		end
		// hydro: function find_byte_avx2(ptr: *const u8, len: usize, b0: u8): (usize, bool)
		contract find_byte_avx2
			inputs    rdi, rsi, rdx
			outputs   rax, rdx
			clobbers  rcx, r8..r11, ymm0..ymm5, flags
			stack_max 0
			stack_net 0
		end
		// hydro: function find_byte2_avx2(ptr: *const u8, len: usize, b0: u8, b1: u8): (usize, bool)
		contract find_byte2_avx2
			inputs    rdi, rsi, rdx, rcx
			outputs   rax, rdx
			clobbers  rcx, r8..r11, ymm0..ymm5, flags
			stack_max 0
			stack_net 0
		end
		// hydro: function find_byte3_avx2(ptr: *const u8, len: usize, packed_b012: u32): (usize, bool)
		contract find_byte3_avx2
			inputs    rdi, rsi, rdx
			outputs   rax, rdx
			clobbers  rcx, r8..r11, ymm0..ymm5, flags
			stack_max 0
			stack_net 0
		end
		// hydro: function find_mem_avx2(hay: *const u8, hay_len: usize, nd: *const MemNeedle): (usize, bool)
		contract find_mem_avx2
			inputs    rdi, rsi, rdx
			outputs   rax, rdx
			clobbers  rcx, rsi, rdi, r8..r11, ymm0..ymm5, flags
			stack_max 24
			stack_net 0
		end
		// hydro: function find_mem_raw_avx2(hay: *const u8, hay_len: usize, needle: *const u8, needle_len: usize): (usize, bool)
		contract find_mem_raw_avx2
			inputs    rdi, rsi, rdx, rcx
			outputs   rax, rdx
			clobbers  rcx, rsi, rdi, r8..r11, ymm0..ymm5, flags
			stack_max 56
			stack_net 0
		end
		// hydro: function teddy_1mask_avx2(hay: *const u8, hay_len: usize, tbl: *const TeddyTable): (usize, u64)
		contract teddy_1mask_avx2
			inputs    rdi, rsi, rdx
			outputs   rax, rdx
			clobbers  rcx, r8..r11, ymm0..ymm5, flags
			stack_max 0
			stack_net 0
		end
		// hydro: function teddy_2mask_avx2(hay: *const u8, hay_len: usize, tbl: *const TeddyTable): (usize, u64)
		contract teddy_2mask_avx2
			inputs    rdi, rsi, rdx
			outputs   rax, rdx
			clobbers  rcx, r8..r11, ymm0..ymm8, flags
			stack_max 0
			stack_net 0
		end
		// hydro: function is_ascii(ptr: *const u8, len: usize): bool
		contract is_ascii
			inputs    rdi, rsi
			outputs   rax
			clobbers  rcx, r8, xmm0..xmm5, flags
			stack_max 0
			stack_net 0
		end
		// hydro: function is_ascii_avx2(ptr: *const u8, len: usize): bool
		contract is_ascii_avx2
			inputs    rdi, rsi
			outputs   rax
			clobbers  rcx, r8, ymm0..ymm5, flags
			stack_max 0
			stack_net 0
		end
		// hydro: function scan_json_escape_simd(ptr: *const u8, len: usize): usize
		contract scan_json_escape_simd
			inputs    rdi, rsi
			outputs   rax
			clobbers  rcx, r8, xmm0..xmm5, flags
			stack_max 0
			stack_net 0
		end
		// hydro: function scan_json_str_simd(ptr: *const u8, len: usize): usize
		contract scan_json_str_simd
			inputs    rdi, rsi
			outputs   rax
			clobbers  rcx, r8, xmm0..xmm5, flags
			stack_max 0
			stack_net 0
		end
		// hydro: function skip_json_ws_simd(ptr: *const u8, len: usize): usize
		contract skip_json_ws_simd
			inputs    rdi, rsi
			outputs   rax
			clobbers  rcx, r8, xmm0..xmm5, flags
			stack_max 0
			stack_net 0
		end
		// hydro: function scan_json_escape_avx2(ptr: *const u8, len: usize): usize
		contract scan_json_escape_avx2
			inputs    rdi, rsi
			outputs   rax
			clobbers  rcx, r8, ymm0..ymm5, flags
			stack_max 0
			stack_net 0
		end
		// hydro: function scan_json_str_avx2(ptr: *const u8, len: usize): usize
		contract scan_json_str_avx2
			inputs    rdi, rsi
			outputs   rax
			clobbers  rcx, r8, ymm0..ymm5, flags
			stack_max 0
			stack_net 0
		end
		// hydro: function skip_json_ws_avx2(ptr: *const u8, len: usize): usize
		contract skip_json_ws_avx2
			inputs    rdi, rsi
			outputs   rax
			clobbers  rcx, r8, ymm0..ymm5, flags
			stack_max 0
			stack_net 0
		end
		// hydro: function scan_json_str_u16_simd(ptr: *const u16, len: usize): usize
		contract scan_json_str_u16_simd
			inputs    rdi, rsi
			outputs   rax
			clobbers  rcx, r8, xmm0..xmm5, flags
			stack_max 0
			stack_net 0
		end
		// hydro: function scan_json_str_u16_avx2(ptr: *const u16, len: usize): usize
		contract scan_json_str_u16_avx2
			inputs    rdi, rsi
			outputs   rax
			clobbers  rcx, r8, ymm0..ymm5, flags
			stack_max 0
			stack_net 0
		end
		// hydro: function scan_bare_key_simd(ptr: *const u8, len: usize): usize
		contract scan_bare_key_simd
			inputs    rdi, rsi
			outputs   rax
			clobbers  rcx, r8, r9, xmm0..xmm5, flags
			stack_max 0
			stack_net 0
		end
		// hydro: function scan_bare_key_avx2(ptr: *const u8, len: usize): usize
		contract scan_bare_key_avx2
			inputs    rdi, rsi
			outputs   rax
			clobbers  rcx, r8, r9, ymm0..ymm5, flags
			stack_max 0
			stack_net 0
		end
		// hydro: function scan_toml_str_simd(ptr: *const u8, len: usize): usize
		contract scan_toml_str_simd
			inputs    rdi, rsi
			outputs   rax
			clobbers  rcx, r8, xmm0..xmm5, flags
			stack_max 0
			stack_net 0
		end
		// hydro: function scan_toml_str_avx2(ptr: *const u8, len: usize): usize
		contract scan_toml_str_avx2
			inputs    rdi, rsi
			outputs   rax
			clobbers  rcx, r8, ymm0..ymm5, flags
			stack_max 0
			stack_net 0
		end
		// hydro: function scan_lit_str_simd(ptr: *const u8, len: usize): usize
		contract scan_lit_str_simd
			inputs    rdi, rsi
			outputs   rax
			clobbers  rcx, r8, xmm0..xmm5, flags
			stack_max 0
			stack_net 0
		end
		// hydro: function scan_lit_str_avx2(ptr: *const u8, len: usize): usize
		contract scan_lit_str_avx2
			inputs    rdi, rsi
			outputs   rax
			clobbers  rcx, r8, ymm0..ymm5, flags
			stack_max 0
			stack_net 0
		end
		// hydro: function copy_escape_quoted_simd(dst: *u8, dst_cap: usize, src: *const u8, src_len: usize): (usize, bool)
		contract copy_escape_quoted_simd
			inputs    rdi, rsi, rdx, rcx
			outputs   rax, rdx
			clobbers  rdi, rsi, rcx, r8..r11, xmm0..xmm5, flags
			stack_max 0
			stack_net 0
		end
		// hydro: function copy_escape_quoted_avx2(dst: *u8, dst_cap: usize, src: *const u8, src_len: usize): (usize, bool)
		contract copy_escape_quoted_avx2
			inputs    rdi, rsi, rdx, rcx
			outputs   rax, rdx
			clobbers  rdi, rsi, rcx, r8..r11, ymm0..ymm5, flags
			stack_max 0
			stack_net 0
		end
	end
end

// ============================================================================
// Region rodata: English/Code Byte Frequency Table (0 = rarest, 255 = commonest)
// Modeled after Rust memchr::memmem::rarebytes frequency ranking.
// ============================================================================

region rodata, align=16
_byte_freq:
	// 0x00..0x0F
	byte 55, 52, 51, 50, 49, 48, 47, 46, 45, 103, 242, 66, 67, 229, 44, 43
	// 0x10..0x1F
	byte 42, 41, 40, 39, 38, 37, 36, 35, 34, 33, 32, 31, 30, 29, 28, 27
	// 0x20..0x2F (' ' .. '/')
	byte 255, 81, 180, 120, 82, 83, 95, 155, 175, 176, 130, 110, 215, 200, 225, 165
	// 0x30..0x3F ('0' .. '?')
	byte 195, 190, 178, 170, 162, 160, 158, 154, 156, 152, 172, 168, 145, 185, 146, 90
	// 0x40..0x4F ('@' .. 'O')
	byte 78, 140, 115, 138, 128, 148, 118, 112, 122, 135, 70, 88, 126, 124, 132, 130
	// 0x50..0x5F ('P' .. '_')
	byte 125, 65, 134, 142, 144, 108, 86, 106, 75, 92, 62, 140, 116, 141, 72, 198
	// 0x60..0x6F ('`' .. 'o')
	byte 74, 245, 182, 218, 222, 252, 196, 192, 228, 240, 105, 150, 224, 208, 241, 244
	// 0x70..0x7F ('p' .. DEL)
	byte 205, 98, 238, 239, 248, 214, 164, 186, 129, 194, 102, 150, 112, 151, 80, 26
	// 0x80..0xFF (non-ASCII / UTF-8 continuation & lead bytes: rarer than ASCII text)
	byte 60, 58, 57, 56, 54, 53, 49, 48, 47, 46, 45, 44, 43, 42, 41, 40
	byte 39, 38, 37, 36, 35, 34, 33, 32, 31, 30, 29, 28, 27, 26, 25, 24
	byte 25, 24, 23, 22, 21, 20, 19, 18, 17, 16, 15, 14, 13, 12, 11, 10
	byte 20, 19, 18, 17, 16, 15, 14, 13, 12, 11, 10, 9, 8, 7, 6, 5
	byte 18, 17, 45, 50, 22, 21, 20, 19, 18, 17, 16, 15, 14, 13, 12, 11
	byte 16, 15, 14, 13, 12, 11, 10, 9, 8, 7, 6, 5, 4, 3, 2, 1
	byte 30, 28, 35, 25, 20, 19, 18, 17, 16, 15, 14, 13, 12, 11, 10, 9
	byte 22, 10, 9, 8, 7, 6, 5, 4, 3, 2, 1, 1, 1, 1, 1, 1

_mask_0f_16:
	byte 0x0f, 0x0f, 0x0f, 0x0f, 0x0f, 0x0f, 0x0f, 0x0f
	byte 0x0f, 0x0f, 0x0f, 0x0f, 0x0f, 0x0f, 0x0f, 0x0f
_jstr_qt_16:
	byte 0x22, 0x22, 0x22, 0x22, 0x22, 0x22, 0x22, 0x22
	byte 0x22, 0x22, 0x22, 0x22, 0x22, 0x22, 0x22, 0x22
_jstr_bs_16:
	byte 0x5c, 0x5c, 0x5c, 0x5c, 0x5c, 0x5c, 0x5c, 0x5c
	byte 0x5c, 0x5c, 0x5c, 0x5c, 0x5c, 0x5c, 0x5c, 0x5c
_jstr_ctl_16:
	byte 0x1f, 0x1f, 0x1f, 0x1f, 0x1f, 0x1f, 0x1f, 0x1f
	byte 0x1f, 0x1f, 0x1f, 0x1f, 0x1f, 0x1f, 0x1f, 0x1f
_ws_20_16:
	byte 0x20, 0x20, 0x20, 0x20, 0x20, 0x20, 0x20, 0x20
	byte 0x20, 0x20, 0x20, 0x20, 0x20, 0x20, 0x20, 0x20
_ws_09_16:
	byte 0x09, 0x09, 0x09, 0x09, 0x09, 0x09, 0x09, 0x09
	byte 0x09, 0x09, 0x09, 0x09, 0x09, 0x09, 0x09, 0x09
_ws_0a_16:
	byte 0x0a, 0x0a, 0x0a, 0x0a, 0x0a, 0x0a, 0x0a, 0x0a
	byte 0x0a, 0x0a, 0x0a, 0x0a, 0x0a, 0x0a, 0x0a, 0x0a
_ws_0d_16:
_ws_0d_32:
	byte 0x0d, 0x0d, 0x0d, 0x0d, 0x0d, 0x0d, 0x0d, 0x0d
	byte 0x0d, 0x0d, 0x0d, 0x0d, 0x0d, 0x0d, 0x0d, 0x0d
	byte 0x0d, 0x0d, 0x0d, 0x0d, 0x0d, 0x0d, 0x0d, 0x0d
	byte 0x0d, 0x0d, 0x0d, 0x0d, 0x0d, 0x0d, 0x0d, 0x0d
_jstr16_ctl_16:
_jstr16_ctl_32:
	byte 0x1f, 0x00, 0x1f, 0x00, 0x1f, 0x00, 0x1f, 0x00
	byte 0x1f, 0x00, 0x1f, 0x00, 0x1f, 0x00, 0x1f, 0x00
	byte 0x1f, 0x00, 0x1f, 0x00, 0x1f, 0x00, 0x1f, 0x00
	byte 0x1f, 0x00, 0x1f, 0x00, 0x1f, 0x00, 0x1f, 0x00
_jstr16_qt_16:
_jstr16_qt_32:
	byte 0x22, 0x00, 0x22, 0x00, 0x22, 0x00, 0x22, 0x00
	byte 0x22, 0x00, 0x22, 0x00, 0x22, 0x00, 0x22, 0x00
	byte 0x22, 0x00, 0x22, 0x00, 0x22, 0x00, 0x22, 0x00
	byte 0x22, 0x00, 0x22, 0x00, 0x22, 0x00, 0x22, 0x00
_jstr16_bs_16:
_jstr16_bs_32:
	byte 0x5c, 0x00, 0x5c, 0x00, 0x5c, 0x00, 0x5c, 0x00
	byte 0x5c, 0x00, 0x5c, 0x00, 0x5c, 0x00, 0x5c, 0x00
	byte 0x5c, 0x00, 0x5c, 0x00, 0x5c, 0x00, 0x5c, 0x00
	byte 0x5c, 0x00, 0x5c, 0x00, 0x5c, 0x00, 0x5c, 0x00
_jstr16_smask_16:
_jstr16_smask_32:
	byte 0x00, 0xf8, 0x00, 0xf8, 0x00, 0xf8, 0x00, 0xf8
	byte 0x00, 0xf8, 0x00, 0xf8, 0x00, 0xf8, 0x00, 0xf8
	byte 0x00, 0xf8, 0x00, 0xf8, 0x00, 0xf8, 0x00, 0xf8
	byte 0x00, 0xf8, 0x00, 0xf8, 0x00, 0xf8, 0x00, 0xf8
_jstr16_surr_16:
_jstr16_surr_32:
	byte 0x00, 0xd8, 0x00, 0xd8, 0x00, 0xd8, 0x00, 0xd8
	byte 0x00, 0xd8, 0x00, 0xd8, 0x00, 0xd8, 0x00, 0xd8
	byte 0x00, 0xd8, 0x00, 0xd8, 0x00, 0xd8, 0x00, 0xd8
	byte 0x00, 0xd8, 0x00, 0xd8, 0x00, 0xd8, 0x00, 0xd8
_bare_key_lut:
	// 0x00..0x1F
	byte 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0
	byte 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0
	// 0x20..0x2F ('-' = 0x2D)
	byte 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 1, 0, 0
	// 0x30..0x3F ('0'..'9')
	byte 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 0, 0, 0, 0, 0, 0
	// 0x40..0x4F ('A'..'O')
	byte 0, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1
	// 0x50..0x5F ('P'..'Z', '_' = 0x5F)
	byte 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 0, 0, 0, 0, 1
	// 0x60..0x6F ('a'..'o')
	byte 0, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1
	// 0x70..0x7F ('p'..'z')
	byte 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 0, 0, 0, 0, 0
	// 0x80..0xFF
	byte 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0
	byte 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0
	byte 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0
	byte 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0
	byte 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0
	byte 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0
	byte 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0
	byte 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0
_ws_09_32:
	byte 0x09, 0x09, 0x09, 0x09, 0x09, 0x09, 0x09, 0x09
	byte 0x09, 0x09, 0x09, 0x09, 0x09, 0x09, 0x09, 0x09
	byte 0x09, 0x09, 0x09, 0x09, 0x09, 0x09, 0x09, 0x09
	byte 0x09, 0x09, 0x09, 0x09, 0x09, 0x09, 0x09, 0x09
_bk_1f_16:
_bk_1f_32:
	byte 0x1f, 0x1f, 0x1f, 0x1f, 0x1f, 0x1f, 0x1f, 0x1f
	byte 0x1f, 0x1f, 0x1f, 0x1f, 0x1f, 0x1f, 0x1f, 0x1f
	byte 0x1f, 0x1f, 0x1f, 0x1f, 0x1f, 0x1f, 0x1f, 0x1f
	byte 0x1f, 0x1f, 0x1f, 0x1f, 0x1f, 0x1f, 0x1f, 0x1f
_bk_50_16:
_bk_50_32:
	byte 0x50, 0x50, 0x50, 0x50, 0x50, 0x50, 0x50, 0x50
	byte 0x50, 0x50, 0x50, 0x50, 0x50, 0x50, 0x50, 0x50
	byte 0x50, 0x50, 0x50, 0x50, 0x50, 0x50, 0x50, 0x50
	byte 0x50, 0x50, 0x50, 0x50, 0x50, 0x50, 0x50, 0x50
_bk_9a_16:
_bk_9a_32:
	byte 0x9a, 0x9a, 0x9a, 0x9a, 0x9a, 0x9a, 0x9a, 0x9a
	byte 0x9a, 0x9a, 0x9a, 0x9a, 0x9a, 0x9a, 0x9a, 0x9a
	byte 0x9a, 0x9a, 0x9a, 0x9a, 0x9a, 0x9a, 0x9a, 0x9a
	byte 0x9a, 0x9a, 0x9a, 0x9a, 0x9a, 0x9a, 0x9a, 0x9a
_bk_8a_16:
_bk_8a_32:
	byte 0x8a, 0x8a, 0x8a, 0x8a, 0x8a, 0x8a, 0x8a, 0x8a
	byte 0x8a, 0x8a, 0x8a, 0x8a, 0x8a, 0x8a, 0x8a, 0x8a
	byte 0x8a, 0x8a, 0x8a, 0x8a, 0x8a, 0x8a, 0x8a, 0x8a
	byte 0x8a, 0x8a, 0x8a, 0x8a, 0x8a, 0x8a, 0x8a, 0x8a
_bk_2d_16:
_bk_2d_32:
	byte 0x2d, 0x2d, 0x2d, 0x2d, 0x2d, 0x2d, 0x2d, 0x2d
	byte 0x2d, 0x2d, 0x2d, 0x2d, 0x2d, 0x2d, 0x2d, 0x2d
	byte 0x2d, 0x2d, 0x2d, 0x2d, 0x2d, 0x2d, 0x2d, 0x2d
	byte 0x2d, 0x2d, 0x2d, 0x2d, 0x2d, 0x2d, 0x2d, 0x2d
_bk_5f_16:
_bk_5f_32:
	byte 0x5f, 0x5f, 0x5f, 0x5f, 0x5f, 0x5f, 0x5f, 0x5f
	byte 0x5f, 0x5f, 0x5f, 0x5f, 0x5f, 0x5f, 0x5f, 0x5f
	byte 0x5f, 0x5f, 0x5f, 0x5f, 0x5f, 0x5f, 0x5f, 0x5f
	byte 0x5f, 0x5f, 0x5f, 0x5f, 0x5f, 0x5f, 0x5f, 0x5f
_tstr_7f_16:
_tstr_7f_32:
	byte 0x7f, 0x7f, 0x7f, 0x7f, 0x7f, 0x7f, 0x7f, 0x7f
	byte 0x7f, 0x7f, 0x7f, 0x7f, 0x7f, 0x7f, 0x7f, 0x7f
	byte 0x7f, 0x7f, 0x7f, 0x7f, 0x7f, 0x7f, 0x7f, 0x7f
	byte 0x7f, 0x7f, 0x7f, 0x7f, 0x7f, 0x7f, 0x7f, 0x7f
_lstr_27_16:
_lstr_27_32:
	byte 0x27, 0x27, 0x27, 0x27, 0x27, 0x27, 0x27, 0x27
	byte 0x27, 0x27, 0x27, 0x27, 0x27, 0x27, 0x27, 0x27
	byte 0x27, 0x27, 0x27, 0x27, 0x27, 0x27, 0x27, 0x27
	byte 0x27, 0x27, 0x27, 0x27, 0x27, 0x27, 0x27, 0x27
end

// ============================================================================
// Region text: Layer 1 GP-Only Scalar Routines & Table Builders (Portable 6-ABI)
// ============================================================================

region text, align=16

align 4
mem_needle_init:
	do
		let out @ abi.s0, nptr @ abi.s1, nlen @ abi.s2
		let r1_off @ abi.s3, r2_off @ abi.s4
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let t0 @ abi.t0, t1 @ abi.t1
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(r1_r: u64, r2_r: u64, ftbl: u64), align 16
			out  := a0
			nptr := a1
			nlen := a2
			mem64[out + MemNeedle.ptr] = nptr
			mem64[out + MemNeedle.len] = nlen
			r1_off = 0
			r2_off = 0
			if nlen >u 1 then
				addr @t0, _byte_freq
				mem64[stack + frame.ftbl] = t0
				// Start with rarest = off 0, 2nd rarest = off nlen-1
				t1 = mem8[nptr]
				t1 = mem8[t0 + t1]
				mem64[stack + frame.r1_r] = t1
				r2_off = nlen
				r2_off -= 1
				t1 = mem8[nptr + r2_off]
				t1 = mem8[t0 + t1]
				mem64[stack + frame.r2_r] = t1
				// Ensure r1_r <= r2_r
				a0 = mem64[stack + frame.r1_r]
				if t1 <u a0 then
					mem64[stack + frame.r1_r] = t1
					mem64[stack + frame.r2_r] = a0
					r1_off := r2_off
					r2_off = 0
				end
				// Scan interior positions 1 .. nlen-2 (prefer distinct byte values for r2)
				a1 = 1
				a2 = nlen
				a2 -= 1
				while a1 <u a2 do
					t0 = mem64[stack + frame.ftbl]
					t1 = mem8[nptr + a1]
					t1 = mem8[t0 + t1]
					a0 = mem64[stack + frame.r1_r]
					if t1 <u a0 then
						// Demote old r1 to r2
						mem64[stack + frame.r2_r] = a0
						r2_off := r1_off
						mem64[stack + frame.r1_r] = t1
						r1_off := a1
					else
						a0 = mem64[stack + frame.r2_r]
						if t1 <u a0 then
							// Avoid picking same byte as r1 if possible
							t0 = mem8[nptr + r1_off]
							a0 = mem8[nptr + a1]
							if a0 ~= t0 then
								mem64[stack + frame.r2_r] = t1
								r2_off := a1
							end
						end
					end
					a1 += 1
				end
			end
			mem32[out + MemNeedle.rare1_off] = r1_off:32
			mem32[out + MemNeedle.rare2_off] = r2_off:32
		end
		ret
	end

align 4
teddy_init:
	do
		let tbl @ abi.arg0, i @ abi.t0, z @ abi.t1
		z = 0
		i = 0
		while i <u 64 do
			mem64[tbl + i] = z
			i += 8
		end
		ret
	end

align 4
teddy_add:
	do
		let tbl @ abi.arg0, bkt @ abi.arg1, ch0 @ abi.arg2, ch1 @ abi.arg3
		let bit @ abi.t0, nib @ abi.t1
		bkt &= 7
		bit = 1
		while bkt >u 0 do
			bit <<= 1
			bkt -= 1
		end
		// Byte 0 lo/hi nibbles
		nib := ch0
		nib &= 15
		bkt = mem8[tbl + nib]
		bkt |= bit
		mem8[tbl + nib] = bkt
		nib := ch0
		nib >>= 4
		nib &= 15
		nib += 16
		bkt = mem8[tbl + nib]
		bkt |= bit
		mem8[tbl + nib] = bkt
		// Byte 1 lo/hi nibbles
		nib := ch1
		nib &= 15
		nib += 32
		bkt = mem8[tbl + nib]
		bkt |= bit
		mem8[tbl + nib] = bkt
		nib := ch1
		nib >>= 4
		nib &= 15
		nib += 48
		bkt = mem8[tbl + nib]
		bkt |= bit
		mem8[tbl + nib] = bkt
		ret
	end

align 4
find_byte_scalar:
	do
		let ptr @ abi.arg0, len @ abi.arg1, ch0 @ abi.arg2
		let r0 @ abi.ret0, r1 @ abi.ret1, i @ abi.t0, c @ abi.t1
		ch0 &= 0xff
		i = 0
		while i <u len do
			c = mem8[ptr + i]
			if c == ch0 then
				r0 := i
				r1 = 1
				ret
			end
			i += 1
		end
		r0 = 0
		r1 = 0
		ret
	end

align 4
find_byte2_scalar:
	do
		let ptr @ abi.arg0, len @ abi.arg1, ch0 @ abi.arg2, ch1 @ abi.arg3
		let r0 @ abi.ret0, r1 @ abi.ret1, i @ abi.t0, c @ abi.t1
		ch0 &= 0xff
		ch1 &= 0xff
		i = 0
		while i <u len do
			c = mem8[ptr + i]
			if c == ch0 then
				r0 := i
				r1 = 1
				ret
			end
			if c == ch1 then
				r0 := i
				r1 = 1
				ret
			end
			i += 1
		end
		r0 = 0
		r1 = 0
		ret
	end

align 4
find_byte3_scalar:
	do
		let ptr @ abi.s0, len @ abi.s1, ch0 @ abi.s2, ch1 @ abi.s3, ch2 @ abi.s4
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let r0 @ abi.ret0, r1 @ abi.ret1, i @ abi.t0, c @ abi.t1
		frame save abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			ptr := a0
			len := a1
			ch0 := a2
			ch0 &= 0xff
			ch1 := a2
			ch1 >>= 8
			ch1 &= 0xff
			ch2 := a2
			ch2 >>= 16
			ch2 &= 0xff
			i = 0
			while i <u len do
				c = mem8[ptr + i]
				if c == ch0 then
					r0 := i
					r1 = 1
					goto .done
				end
				if c == ch1 then
					r0 := i
					r1 = 1
					goto .done
				end
				if c == ch2 then
					r0 := i
					r1 = 1
					goto .done
				end
				i += 1
			end
			r0 = 0
			r1 = 0
			.done:
		end
		ret
	end

align 4
find_mem_scalar:
	do
		let hay @ abi.s0, hlen @ abi.s1, nptr @ abi.s2, nlen @ abi.s3, r1_off @ abi.s4
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let r0 @ abi.ret0, r1 @ abi.ret1, t0 @ abi.t0, t1 @ abi.t1
		frame save abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(r2_off: u64, rb1: u64, rb2: u64, lim: u64), align 16
			hay  := a0
			hlen := a1
			nptr = mem64[a2 + MemNeedle.ptr]
			nlen = mem64[a2 + MemNeedle.len]
			if nlen == 0 then
				r0 = 0
				r1 = 1
				goto .done
			end
			if hlen <u nlen then
				r0 = 0
				r1 = 0
				goto .done
			end
			r1_off:32 = mem32[a2 + MemNeedle.rare1_off]
			t0:32 = mem32[a2 + MemNeedle.rare2_off]
			mem64[stack + frame.r2_off] = t0
			t1 = mem8[nptr + r1_off]
			mem64[stack + frame.rb1] = t1
			t1 = mem8[nptr + t0]
			mem64[stack + frame.rb2] = t1
			t0 = hlen
			t0 -= nlen
			mem64[stack + frame.lim] = t0

			a0 = 0
			.outer:
			t0 = mem64[stack + frame.lim]
			if a0 >u t0 then
				goto .miss
			end
			t0 := hay
			t0 += a0
			t1 = mem8[t0 + r1_off]
			a1 = mem64[stack + frame.rb1]
			if t1 == a1 then
				a1 = mem64[stack + frame.r2_off]
				t1 = mem8[t0 + a1]
				a2 = mem64[stack + frame.rb2]
				if t1 == a2 then
					a1 = 0
					while a1 <u nlen do
						t1 = mem8[t0 + a1]
						a2 = mem8[nptr + a1]
						if t1 ~= a2 then
							goto .next_pos
						end
						a1 += 1
					end
					r0 := a0
					r1 = 1
					goto .done
				end
			end
			.next_pos:
			a0 += 1
			goto .outer
			.miss:
			r0 = 0
			r1 = 0
			.done:
		end
		ret
	end

align 4
find_mem_raw_scalar:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let r0 @ abi.ret0, r1 @ abi.ret1, t0 @ abi.t0
		if a3 == 0 then
			r0 = 0
			r1 = 1
			ret
		end
		if a1 <u a3 then
			r0 = 0
			r1 = 0
			ret
		end
		if a3 == 1 then
			a2 = mem8[a2]
			tail_invoke find_byte_scalar
		end
		frame save abi.lr, locals(nd: u8[24]), align 16
			addr_stack @t0, frame.nd
			mem64[t0 + MemNeedle.ptr] = a2
			mem64[t0 + MemNeedle.len] = a3
			a2 = 0
			mem32[t0 + MemNeedle.rare1_off] = a2:32
			a3 -= 1
			mem32[t0 + MemNeedle.rare2_off] = a3:32
			a2 := t0
			invoke find_mem_scalar
		end
		ret
	end

align 4
teddy_1mask_scalar:
	do
		let hay @ abi.s0, hlen @ abi.s1, tbl @ abi.s2, i @ abi.s3
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let r0 @ abi.ret0, r1 @ abi.ret1, t0 @ abi.t0, t1 @ abi.t1
		frame save abi.s0, abi.s1, abi.s2, abi.s3, align 16
			hay  := a0
			hlen := a1
			tbl  := a2
			i = 0
			while i <u hlen do
				a0 = mem8[hay + i]
				t0 := a0
				t0 &= 15
				t0 = mem8[tbl + t0]
				t1 := a0
				t1 >>= 4
				t1 += 16
				t1 = mem8[tbl + t1]
				t0 &= t1
				if t0 ~= 0 then
					r0 := i
					r1 := t0
					goto .done
				end
				i += 1
			end
			r0 = 0
			r1 = 0
			.done:
		end
		ret
	end

align 4
teddy_2mask_scalar:
	do
		let hay @ abi.s0, hlen @ abi.s1, tbl @ abi.s2, i @ abi.s3
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let r0 @ abi.ret0, r1 @ abi.ret1, t0 @ abi.t0, t1 @ abi.t1
		frame save abi.s0, abi.s1, abi.s2, abi.s3, align 16
			hay  := a0
			hlen := a1
			tbl  := a2
			if hlen <u 2 then
				r0 = 0
				r1 = 0
				goto .done
			end
			hlen -= 1
			i = 0
			while i <u hlen do
				a0 = mem8[hay + i]
				t0 := a0
				t0 &= 15
				t0 = mem8[tbl + t0]
				t1 := a0
				t1 >>= 4
				t1 += 16
				t1 = mem8[tbl + t1]
				t0 &= t1
				if t0 ~= 0 then
					a1 := hay
					a1 += i
					a1 = mem8[a1 + 1]
					t1 := a1
					t1 &= 15
					t1 += 32
					t1 = mem8[tbl + t1]
					t0 &= t1
					t1 := a1
					t1 >>= 4
					t1 += 48
					t1 = mem8[tbl + t1]
					t0 &= t1
					if t0 ~= 0 then
						r0 := i
						r1 := t0
						goto .done
					end
				end
				i += 1
			end
			r0 = 0
			r1 = 0
			.done:
		end
		ret
	end

align 4
is_ascii_scalar:
	do
		let ptr @ abi.arg0, rem @ abi.arg1
		let w @ abi.t0, m @ abi.t1
		let r0 @ abi.ret0
		movi @m, 0x8080808080808080
		while rem >=u 8 do
			w = mem64[ptr]
			w &= m
			if w ~= 0 then
				r0 = 0
				ret
			end
			ptr += 8
			rem -= 8
		end
		while rem ~= 0 do
			m = mem8[ptr]
			if m >=u 0x80 then
				r0 = 0
				ret
			end
			ptr += 1
			rem -= 1
		end
		r0 = 1
		ret
	end

align 4
scan_ident_ascii: // advise:ignore prefix-stutter
	do
		let ptr @ abi.arg0, len @ abi.arg1
		let i @ abi.t0, c @ abi.t1
		let r0 @ abi.ret0
		i = 0
		while i <u len do
			c = mem8[ptr + i]
			if c >=u 65 then
				if c <=u 90 then
					goto .ok
				end
			end
			if c >=u 97 then
				if c <=u 122 then
					goto .ok
				end
			end
			if c >=u 48 then
				if c <=u 57 then
					goto .ok
				end
			end
			if c == 95 then
				goto .ok
			end
			if c == 36 then
				goto .ok
			end
			r0 := i
			ret
			.ok:
			i += 1
		end
		r0 := len
		ret
	end

align 4
scan_json_str: // advise:ignore prefix-stutter
scan_json_escape_scalar: // advise:ignore prefix-stutter
	do
		let ptr @ abi.arg0, len @ abi.arg1
		let r0 @ abi.ret0, i @ abi.t0, c @ abi.t1
		i = 0
		while i <u len do
			c = mem8[ptr + i]
			if c <u 0x20 then
				r0 := i
				ret
			end
			if c == '"' then
				r0 := i
				ret
			end
			if c == '\\' then
				r0 := i
				ret
			end
			i += 1
		end
		r0 := len
		ret
	end

align 4
skip_json_ws:
	do
		let ptr @ abi.arg0, len @ abi.arg1
		let r0 @ abi.ret0, i @ abi.t0, c @ abi.t1
		i = 0
		while i <u len do
			c = mem8[ptr + i]
			if c ~= 0x20 then
				if c ~= 0x09 then
					if c ~= 0x0a then
						if c ~= 0x0d then
							r0 := i
							ret
						end
					end
				end
			end
			i += 1
		end
		r0 := len
		ret
	end

align 4
scan_json_str_u16: // advise:ignore prefix-stutter
	do
		let ptr @ abi.arg0, len @ abi.arg1, off @ abi.arg2
		let r0 @ abi.ret0, i @ abi.t0, c @ abi.t1
		i = 0
		while i <u len do
			off := i
			off <<= 1
			c = mem16[ptr + off]
			if c <u 0x20 then
				r0 := i
				ret
			end
			if c == '"' then
				r0 := i
				ret
			end
			if c == '\\' then
				r0 := i
				ret
			end
			off := c
			off >>= 11
			if off == 0x1b then
				r0 := i
				ret
			end
			i += 1
		end
		r0 := len
		ret
	end

align 4
scan_bare_key: // advise:ignore prefix-stutter
	do
		let ptr @ abi.arg0, len @ abi.arg1, tbl @ abi.arg2
		let r0 @ abi.ret0, i @ abi.t0, c @ abi.t1
		addr @tbl, _bare_key_lut
		i = 0
		while i <u len do
			c = mem8[ptr + i]
			c = mem8[tbl + c]
			if c == 0 then
				r0 := i
				ret
			end
			i += 1
		end
		r0 := len
		ret
	end

align 4
scan_toml_str: // advise:ignore prefix-stutter
	do
		let ptr @ abi.arg0, len @ abi.arg1
		let r0 @ abi.ret0, i @ abi.t0, c @ abi.t1
		i = 0
		while i <u len do
			c = mem8[ptr + i]
			if c <u 0x20 then
				r0 := i
				ret
			end
			if c == '"' then
				r0 := i
				ret
			end
			if c == '\\' then
				r0 := i
				ret
			end
			if c == 0x7f then
				r0 := i
				ret
			end
			i += 1
		end
		r0 := len
		ret
	end

align 4
scan_lit_str: // advise:ignore prefix-stutter
	do
		let ptr @ abi.arg0, len @ abi.arg1
		let r0 @ abi.ret0, i @ abi.t0, c @ abi.t1
		i = 0
		while i <u len do
			c = mem8[ptr + i]
			if c <u 0x20 then
				if c ~= 0x09 then
					r0 := i
					ret
				end
			elseif c == 0x27 then
				r0 := i
				ret
			elseif c == 0x7f then
				r0 := i
				ret
			end
			i += 1
		end
		r0 := len
		ret
	end

align 4
copy_escape_quoted:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let dst_start @ abi.s0, dst @ abi.s1, dst_rem @ abi.s2, src @ abi.s3, src_rem @ abi.s4
		let r0 @ abi.ret0, r1 @ abi.ret1, c @ abi.t0, esc @ abi.t1
		if a3 == 0 then
			r0 = 0
			r1 = 1
			ret
		end
		if a2 == 0 then
			r0 = 0
			r1 = 0
			ret
		end
		if a0 == 0 then
			r0 = 0
			r1 = 0
			ret
		end
		if a1 <u a3 then
			r0 = 0
			r1 = 0
			ret
		end
		frame save abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			dst_start := a0
			dst := a0
			dst_rem := a1
			src := a2
			src_rem := a3
			while src_rem ~= 0 do
				c = mem8[src]
				if c >=u 0x20 then
					if c ~= '"' then
						if c ~= '\\' then
							if c ~= 0x7f then
								if dst_rem <u 1 then
									goto .fail
								end
								mem8[dst] = c
								dst += 1
								dst_rem -= 1
								src += 1
								src_rem -= 1
								continue
							end
						end
					end
				end
				esc = 0
				if c == '"' then
					esc = 0x22
				elseif c == '\\' then
					esc = 0x5c
				elseif c == 0x08 then
					esc = 0x62
				elseif c == 0x09 then
					esc = 0x74
				elseif c == 0x0a then
					esc = 0x6e
				elseif c == 0x0c then
					esc = 0x66
				elseif c == 0x0d then
					esc = 0x72
				end
				if esc ~= 0 then
					if dst_rem <u 2 then
						goto .fail
					end
					a0 = 0x5c
					mem8[dst] = a0
					mem8[dst + 1] = esc
					dst += 2
					dst_rem -= 2
				else
					if dst_rem <u 6 then
						goto .fail
					end
					a0 = 0x5c
					mem8[dst] = a0
					a0 = 0x75
					mem8[dst + 1] = a0
					a0 = 0x30
					mem8[dst + 2] = a0
					mem8[dst + 3] = a0
					a0 := c
					a0 >>= 4
					a0 &= 15
					if a0 <u 10 then
						a0 += 0x30
					else
						a0 += 0x57
					end
					mem8[dst + 4] = a0
					a0 := c
					a0 &= 15
					if a0 <u 10 then
						a0 += 0x30
					else
						a0 += 0x57
					end
					mem8[dst + 5] = a0
					dst += 6
					dst_rem -= 6
				end
				src += 1
				src_rem -= 1
			end
			r0 := dst
			r0 -= dst_start
			r1 = 1
			goto .done
			.fail:
			r0 = 0
			r1 = 0
			.done:
		end
		ret
	end

end

// ============================================================================
// Region text_simd: AArch64 NEON (requires=asimd)
// ============================================================================

if_arch aarch64
	region text_simd, exec, requires=asimd, align=16

	align 4
	find_byte:
		dup v0.16b, w2
		mov x3, x0
		mov x4, x1
	.q64:
		cmp x4, 64
		b.lo .q16
		ldp q1, q2, [x3]
		ldp q3, q4, [x3, 32]
		cmeq v1.16b, v1.16b, v0.16b
		cmeq v2.16b, v2.16b, v0.16b
		cmeq v3.16b, v3.16b, v0.16b
		cmeq v4.16b, v4.16b, v0.16b
		orr v5.16b, v1.16b, v2.16b
		orr v6.16b, v3.16b, v4.16b
		orr v5.16b, v5.16b, v6.16b
		umov x5, v5.d[0]
		umov x6, v5.d[1]
		orr x5, x5, x6
		cbnz x5, .q16
		add x3, x3, 64
		sub x4, x4, 64
		b .q64
	.q16:
		cmp x4, 16
		b.lo .tail
		ldr q1, [x3]
		cmeq v2.16b, v1.16b, v0.16b
		umov x5, v2.d[0]
		umov x6, v2.d[1]
		orr x7, x5, x6
		cbnz x7, .found_vec
		add x3, x3, 16
		sub x4, x4, 16
		b .q16
	.found_vec:
		sub x3, x3, x0
		cbnz x5, .found_lane
		add x3, x3, 8
		mov x5, x6
	.found_lane:
		rbit x5, x5
		clz x5, x5
		lsr x5, x5, 3
		add x0, x3, x5
		mov x1, 1
		ret
	.tail:
		and w2, w2, 0xff
	.b1:
		cbz x4, .not_found
		ldrb w5, [x3]
		cmp w5, w2
		b.eq .found_scalar
		add x3, x3, 1
		sub x4, x4, 1
		b .b1
	.found_scalar:
		sub x0, x3, x0
		mov x1, 1
		ret
	.not_found:
		mov x0, 0
		mov x1, 0
		ret

		align 4
	find_byte2:
		dup v0.16b, w2
		dup v1.16b, w3
		mov x4, x0
		mov x5, x1
	.q64:
		cmp x5, 64
		b.lo .q16
		ldp q2, q3, [x4]
		cmeq v4.16b, v2.16b, v0.16b
		cmeq v5.16b, v2.16b, v1.16b
		orr v4.16b, v4.16b, v5.16b
		cmeq v5.16b, v3.16b, v0.16b
		cmeq v6.16b, v3.16b, v1.16b
		orr v5.16b, v5.16b, v6.16b
		orr v4.16b, v4.16b, v5.16b
		ldp q2, q3, [x4, 32]
		cmeq v5.16b, v2.16b, v0.16b
		cmeq v6.16b, v2.16b, v1.16b
		orr v5.16b, v5.16b, v6.16b
		cmeq v6.16b, v3.16b, v0.16b
		cmeq v7.16b, v3.16b, v1.16b
		orr v6.16b, v6.16b, v7.16b
		orr v5.16b, v5.16b, v6.16b
		orr v4.16b, v4.16b, v5.16b
		umov x6, v4.d[0]
		umov x7, v4.d[1]
		orr x6, x6, x7
		cbnz x6, .q16
		add x4, x4, 64
		sub x5, x5, 64
		b .q64
	.q16:
		cmp x5, 16
		b.lo .tail
		ldr q2, [x4]
		cmeq v3.16b, v2.16b, v0.16b
		cmeq v4.16b, v2.16b, v1.16b
		orr v3.16b, v3.16b, v4.16b
		umov x6, v3.d[0]
		umov x7, v3.d[1]
		orr x2, x6, x7
		cbnz x2, .found_vec
		add x4, x4, 16
		sub x5, x5, 16
		b .q16
	.found_vec:
		sub x4, x4, x0
		cbnz x6, .found_lane
		add x4, x4, 8
		mov x6, x7
	.found_lane:
		rbit x6, x6
		clz x6, x6
		lsr x6, x6, 3
		add x0, x4, x6
		mov x1, 1
		ret
	.tail:
		and w2, w2, 0xff
		and w3, w3, 0xff
	.b1:
		cbz x5, .not_found
		ldrb w6, [x4]
		cmp w6, w2
		b.eq .found_scalar
		cmp w6, w3
		b.eq .found_scalar
		add x4, x4, 1
		sub x5, x5, 1
		b .b1
	.found_scalar:
		sub x0, x4, x0
		mov x1, 1
		ret
	.not_found:
		mov x0, 0
		mov x1, 0
		ret

		align 4
	find_byte3:
		and w7, w2, 0xff
		lsr w8, w2, 8
		and w8, w8, 0xff
		lsr w9, w2, 16
		and w9, w9, 0xff
		dup v0.16b, w7
		dup v1.16b, w8
		dup v2.16b, w9
		mov x3, x0
		mov x4, x1
	.q16:
		cmp x4, 16
		b.lo .b1
		ldr q3, [x3]
		cmeq v4.16b, v3.16b, v0.16b
		cmeq v5.16b, v3.16b, v1.16b
		cmeq v6.16b, v3.16b, v2.16b
		orr v4.16b, v4.16b, v5.16b
		orr v4.16b, v4.16b, v6.16b
		umov x5, v4.d[0]
		umov x6, v4.d[1]
		orr x2, x5, x6
		cbnz x2, .found_vec
		add x3, x3, 16
		sub x4, x4, 16
		b .q16
	.found_vec:
		sub x3, x3, x0
		cbnz x5, .found_lane
		add x3, x3, 8
		mov x5, x6
	.found_lane:
		rbit x5, x5
		clz x5, x5
		lsr x5, x5, 3
		add x0, x3, x5
		mov x1, 1
		ret
	.b1:
		cbz x4, .not_found
		ldrb w5, [x3]
		cmp w5, w7
		b.eq .found_scalar
		cmp w5, w8
		b.eq .found_scalar
		cmp w5, w9
		b.eq .found_scalar
		add x3, x3, 1
		sub x4, x4, 1
		b .b1
	.found_scalar:
		sub x0, x3, x0
		mov x1, 1
		ret
	.not_found:
		mov x0, 0
		mov x1, 0
		ret

		align 4
		// find_mem(x0=hay, x1=hay_len, x2=nd:*MemNeedle) -> (x0=idx, x1=ok)
	find_mem:
		ldr x3, [x2, MemNeedle.ptr]
		ldr x4, [x2, MemNeedle.len]
		cbz x4, .ret_zero_ok
		cmp x1, x4
		b.lo .not_found
		cmp x4, 1
		b.ne .multi
		ldrb w2, [x3]
		b find_byte
	.multi:
		ldr w5, [x2, MemNeedle.rare1_off]
		ldr w6, [x2, MemNeedle.rare2_off]
		ldrb w7, [x3, x5]
		ldrb w8, [x3, x6]
		dup v0.16b, w7
		dup v1.16b, w8
		// rem_starts = hay_len - nlen + 1; cur_off = x9 = 0
		sub x10, x1, x4
		add x10, x10, 1
		mov x9, 0
	.q16:
		cmp x10, 16
		b.lo .scalar
		add x11, x0, x9
		ldr q2, [x11, x5]
		ldr q3, [x11, x6]
		cmeq v2.16b, v2.16b, v0.16b
		cmeq v3.16b, v3.16b, v1.16b
		and v2.16b, v2.16b, v3.16b
		// Pack 16 lane bytes (0x00 or 0xFF) into 64-bit 4-bit-per-byte mask!
		shrn v4.8b, v2.8h, 4
		umov x12, v4.d[0]
		cbz x12, .q16_next
	.hit_loop:
		rbit x13, x12
		clz x13, x13
		lsr x13, x13, 2       // lane k in 0..15 (4 bits per lane!)
		add x14, x9, x13      // candidate start offset
		// Verify full needle at hay + x14
		add x11, x0, x14
		mov x15, 0
	.vloop:
		cmp x15, x4
		b.hs .found_x14
		ldrb w2, [x11, x15]
		ldrb w1, [x3, x15]
		cmp w2, w1
		b.ne .vfail
		add x15, x15, 1
		b .vloop
	.vfail:
		// Clear the 4-bit nibble for lane k: mask &= ~(0xF << (k * 4))
		lsl x13, x13, 2
		mov x15, 15
		lsl x15, x15, x13
		bic x12, x12, x15
		cbnz x12, .hit_loop
	.q16_next:
		add x9, x9, 16
		sub x10, x10, 16
		b .q16
	.scalar:
		cbz x10, .not_found
		add x11, x0, x9
		ldrb w2, [x11, x5]
		cmp w2, w7
		b.ne .s_next
		ldrb w2, [x11, x6]
		cmp w2, w8
		b.ne .s_next
		mov x15, 0
	.svloop:
		cmp x15, x4
		b.hs .found_x9
		ldrb w2, [x11, x15]
		ldrb w1, [x3, x15]
		cmp w2, w1
		b.ne .s_next
		add x15, x15, 1
		b .svloop
	.s_next:
		add x9, x9, 1
		sub x10, x10, 1
		b .scalar
	.found_x14:
		mov x0, x14
		mov x1, 1
		ret
	.found_x9:
		mov x0, x9
		mov x1, 1
		ret
	.ret_zero_ok:
		mov x0, 0
		mov x1, 1
		ret
	.not_found:
		mov x0, 0
		mov x1, 0
		ret

		align 4
		// find_mem_raw(x0=hay, x1=hay_len, x2=needle, x3=needle_len) -> (x0=idx, x1=ok)
	find_mem_raw:
		cbz x3, .ret_zero_ok
		cmp x1, x3
		b.lo .not_found
		cmp x3, 1
		b.ne .multi
		ldrb w2, [x2]
		b find_byte
	.multi:
		sub sp, sp, 32
		str x30, [sp, 24]
		stp x2, x3, [sp]
		sub w4, w3, 1
		str wzr, [sp, 16]
		str w4, [sp, 20]
		mov x2, sp
		bl find_mem
		ldr x30, [sp, 24]
		add sp, sp, 32
		ret
	.ret_zero_ok:
		mov x0, 0
		mov x1, 1
		ret
	.not_found:
		mov x0, 0
		mov x1, 0
		ret

		align 4
		// teddy_1mask(x0=hay, x1=hay_len, x2=tbl:*TeddyTable) -> (x0=offset, x1=bucket_mask)
	teddy_1mask:
		ldp q0, q1, [x2]      // v0=lo0, v1=hi0
		mov w3, 0x0f
		dup v2.16b, w3        // v2=0x0f
		mov x3, x0
		mov x4, x1
	.q16:
		cmp x4, 16
		b.lo .tail
		ldr q3, [x3]
		and v4.16b, v3.16b, v2.16b
		ushr v5.16b, v3.16b, 4
		tbl v6.16b, {v0.16b}, v4.16b
		tbl v7.16b, {v1.16b}, v5.16b
		and v6.16b, v6.16b, v7.16b
		umov x5, v6.d[0]
		umov x6, v6.d[1]
		orr x7, x5, x6
		cbnz x7, .hit_vec
		add x3, x3, 16
		sub x4, x4, 16
		b .q16
	.hit_vec:
		sub x3, x3, x0
		cbnz x5, .hit_lane
		add x3, x3, 8
		mov x5, x6
	.hit_lane:
		rbit x6, x5
		clz x6, x6
		lsr x6, x6, 3         // byte lane k in 0..7
		add x0, x3, x6
		lsl x6, x6, 3
		lsr x1, x5, x6
		and x1, x1, 0xff
		ret
	.tail:
		cbz x4, .miss
		ldrb w5, [x3]
		and w6, w5, 15
		lsr w7, w5, 4
		ldrb w8, [x2, x6]
		add x9, x2, 16
		ldrb w9, [x9, x7]
		and w8, w8, w9
		cbnz w8, .hit_scalar
		add x3, x3, 1
		sub x4, x4, 1
		b .tail
	.hit_scalar:
		sub x0, x3, x0
		mov x1, x8
		ret
	.miss:
		mov x0, 0
		mov x1, 0
		ret

		align 4
		// teddy_2mask(x0=hay, x1=hay_len, x2=tbl:*TeddyTable) -> (x0=offset, x1=bucket_mask)
	teddy_2mask:
		cmp x1, 2
		b.lo .miss
		ldp q0, q1, [x2]          // v0=lo0, v1=hi0
		ldp q2, q3, [x2, 32]      // v2=lo1, v3=hi1
		mov w3, 0x0f
		dup v4.16b, w3            // v4=0x0f
		mov x3, x0
		mov x4, x1
	.q16:
		cmp x4, 17
		b.lo .tail
		ldr q5, [x3]              // bytes i..i+15
		ldr q6, [x3, 1]           // bytes i+1..i+16 (strictly within hay_len!)
		and v7.16b, v5.16b, v4.16b
		ushr v16.16b, v5.16b, 4
		tbl v17.16b, {v0.16b}, v7.16b
		tbl v18.16b, {v1.16b}, v16.16b
		and v17.16b, v17.16b, v18.16b
		and v19.16b, v6.16b, v4.16b
		ushr v20.16b, v6.16b, 4
		tbl v21.16b, {v2.16b}, v19.16b
		tbl v18.16b, {v3.16b}, v20.16b
		and v21.16b, v21.16b, v18.16b
		and v17.16b, v17.16b, v21.16b
		umov x5, v17.d[0]
		umov x6, v17.d[1]
		orr x7, x5, x6
		cbnz x7, .hit_vec
		add x3, x3, 16
		sub x4, x4, 16
		b .q16
	.hit_vec:
		sub x3, x3, x0
		cbnz x5, .hit_lane
		add x3, x3, 8
		mov x5, x6
	.hit_lane:
		rbit x6, x5
		clz x6, x6
		lsr x6, x6, 3
		add x0, x3, x6
		lsl x6, x6, 3
		lsr x1, x5, x6
		and x1, x1, 0xff
		ret
	.tail:
		sub x4, x4, 1             // remaining valid 2-byte start positions
	.tloop:
		cbz x4, .miss
		ldrb w5, [x3]
		and w6, w5, 15
		lsr w7, w5, 4
		ldrb w8, [x2, x6]
		add x9, x2, 16
		ldrb w9, [x9, x7]
		and w8, w8, w9
		cbz w8, .tnext
		ldrb w5, [x3, 1]
		and w6, w5, 15
		lsr w7, w5, 4
		add x10, x2, 32
		ldrb w10, [x10, x6]
		add x11, x2, 48
		ldrb w11, [x11, x7]
		and w8, w8, w10
		and w8, w8, w11
		cbnz w8, .hit_scalar
	.tnext:
		add x3, x3, 1
		sub x4, x4, 1
		b .tloop
	.hit_scalar:
		sub x0, x3, x0
		mov x1, x8
		ret
	.miss:
		mov x0, 0
		mov x1, 0
		ret

		align 4
		// is_ascii(x0=ptr, x1=len) -> x0=1 if every byte < 0x80 else 0
	is_ascii:
		mov x3, x0
		mov x4, x1
		cmp x4, 64
		b.lo .q16
	.q64:
		cmp x4, 64
		b.lo .q16
		ldp q0, q1, [x3]
		ldp q2, q3, [x3, 32]
		umax v4.16b, v0.16b, v1.16b
		umax v5.16b, v2.16b, v3.16b
		umax v4.16b, v4.16b, v5.16b
		umaxv b6, v4.16b
		umov w7, v6.b[0]
		cmp w7, 0x80
		b.hs .no
		add x3, x3, 64
		sub x4, x4, 64
		b .q64
	.q16:
		cmp x4, 16
		b.lo .tail
		ldr q0, [x3]
		umaxv b1, v0.16b
		umov w2, v1.b[0]
		cmp w2, 0x80
		b.hs .no
		add x3, x3, 16
		sub x4, x4, 16
		b .q16
	.tail:
		cbz x4, .yes
		ldrb w2, [x3], 1
		cmp w2, 0x80
		b.hs .no
		sub x4, x4, 1
		b .tail
	.yes:
		mov x0, 1
		ret
	.no:
		mov x0, 0
		ret

		align 4
		// scan_json_str_simd(x0=ptr, x1=len) -> x0=offset (0..len)
	scan_json_str_simd: // advise:ignore prefix-stutter
	scan_json_escape_simd: // advise:ignore prefix-stutter
		mov x3, x0
		mov x4, x1
		cmp x4, 16
		b.lo .b1
		mov w2, 0x22
		dup v0.16b, w2
		mov w2, 0x5c
		dup v1.16b, w2
		mov w2, 0x20
		dup v2.16b, w2
	.q16:
		cmp x4, 16
		b.lo .b1
		ldr q3, [x3]
		cmeq v4.16b, v3.16b, v0.16b
		cmeq v5.16b, v3.16b, v1.16b
		cmhi v6.16b, v2.16b, v3.16b
		orr v4.16b, v4.16b, v5.16b
		orr v4.16b, v4.16b, v6.16b
		umov x5, v4.d[0]
		umov x6, v4.d[1]
		orr x7, x5, x6
		cbnz x7, .found_vec
		add x3, x3, 16
		sub x4, x4, 16
		b .q16
	.found_vec:
		sub x3, x3, x0
		cbnz x5, .found_lane
		add x3, x3, 8
		mov x5, x6
	.found_lane:
		rbit x5, x5
		clz x5, x5
		lsr x5, x5, 3
		add x0, x3, x5
		ret
	.b1:
		cbz x4, .not_found
		ldrb w5, [x3]
		cmp w5, 0x20
		b.lo .found_scalar
		cmp w5, 0x22
		b.eq .found_scalar
		cmp w5, 0x5c
		b.eq .found_scalar
		add x3, x3, 1
		sub x4, x4, 1
		b .b1
	.found_scalar:
		sub x0, x3, x0
		ret
	.not_found:
		mov x0, x1
		ret

		align 4
		// skip_json_ws_simd(x0=ptr, x1=len) -> x0=offset (0..len)
	skip_json_ws_simd:
		mov x3, x0
		mov x4, x1
		cmp x4, 16
		b.lo .b1
		mov w2, 0x20
		dup v0.16b, w2
		mov w2, 0x09
		dup v1.16b, w2
		mov w2, 0x0a
		dup v2.16b, w2
		mov w2, 0x0d
		dup v3.16b, w2
	.q16:
		cmp x4, 16
		b.lo .b1
		ldr q4, [x3]
		cmeq v5.16b, v4.16b, v0.16b
		cmeq v6.16b, v4.16b, v1.16b
		orr v5.16b, v5.16b, v6.16b
		cmeq v6.16b, v4.16b, v2.16b
		orr v5.16b, v5.16b, v6.16b
		cmeq v6.16b, v4.16b, v3.16b
		orr v5.16b, v5.16b, v6.16b
		mvn v5.16b, v5.16b
		umov x5, v5.d[0]
		umov x6, v5.d[1]
		orr x7, x5, x6
		cbnz x7, .found_vec
		add x3, x3, 16
		sub x4, x4, 16
		b .q16
	.found_vec:
		sub x3, x3, x0
		cbnz x5, .found_lane
		add x3, x3, 8
		mov x5, x6
	.found_lane:
		rbit x5, x5
		clz x5, x5
		lsr x5, x5, 3
		add x0, x3, x5
		ret
	.b1:
		cbz x4, .all_ws
		ldrb w5, [x3]
		cmp w5, 0x20
		b.eq .next_b1
		cmp w5, 0x09
		b.eq .next_b1
		cmp w5, 0x0a
		b.eq .next_b1
		cmp w5, 0x0d
		b.ne .found_scalar
	.next_b1:
		add x3, x3, 1
		sub x4, x4, 1
		b .b1
	.found_scalar:
		sub x0, x3, x0
		ret
	.all_ws:
		mov x0, x1
		ret

		align 4
		// scan_json_str_u16_simd(x0=ptr, x1=len) -> x0=offset (0..len)
	scan_json_str_u16_simd: // advise:ignore prefix-stutter
		mov x3, x0
		mov x4, x1
		cmp x4, 8
		b.lo .b1
		mov w2, 0x22
		dup v0.8h, w2
		mov w2, 0x5c
		dup v1.8h, w2
		mov w2, 0x20
		dup v2.8h, w2
		mov w2, 0x1b
		dup v7.8h, w2
	.q8:
		cmp x4, 8
		b.lo .b1
		ldr q3, [x3]
		cmeq v4.8h, v3.8h, v0.8h
		cmeq v5.8h, v3.8h, v1.8h
		cmhi v6.8h, v2.8h, v3.8h
		orr v4.16b, v4.16b, v5.16b
		orr v4.16b, v4.16b, v6.16b
		ushr v5.8h, v3.8h, 11
		cmeq v5.8h, v5.8h, v7.8h
		orr v4.16b, v4.16b, v5.16b
		umov x5, v4.d[0]
		umov x6, v4.d[1]
		orr x7, x5, x6
		cbnz x7, .found_vec
		add x3, x3, 16
		sub x4, x4, 8
		b .q8
	.found_vec:
		sub x3, x3, x0
		lsr x3, x3, 1
		cbnz x5, .found_lane
		add x3, x3, 4
		mov x5, x6
	.found_lane:
		rbit x5, x5
		clz x5, x5
		lsr x5, x5, 4
		add x0, x3, x5
		ret
	.b1:
		cbz x4, .not_found
		ldrh w5, [x3]
		cmp w5, 0x20
		b.lo .found_scalar
		cmp w5, 0x22
		b.eq .found_scalar
		cmp w5, 0x5c
		b.eq .found_scalar
		lsr w6, w5, 11
		cmp w6, 0x1b
		b.eq .found_scalar
		add x3, x3, 2
		sub x4, x4, 1
		b .b1
	.found_scalar:
		sub x0, x3, x0
		lsr x0, x0, 1
		ret
	.not_found:
		mov x0, x1
		ret

		align 4
		// scan_bare_key_simd(x0=ptr, x1=len) -> x0=offset (0..len)
	scan_bare_key_simd: // advise:ignore prefix-stutter
		mov x3, x0
		mov x4, x1
		cmp x4, 16
		b.lo .b1
		mov w2, 0x20
		dup v0.16b, w2
		mov w2, 0x61
		dup v1.16b, w2
		mov w2, 25
		dup v2.16b, w2
		mov w2, 0x30
		dup v3.16b, w2
		mov w2, 9
		dup v4.16b, w2
		mov w2, 0x2d
		dup v5.16b, w2
		mov w2, 0x5f
		dup v6.16b, w2
	.q16:
		cmp x4, 16
		b.lo .b1
		ldr q7, [x3]
		orr v16.16b, v7.16b, v0.16b
		sub v16.16b, v16.16b, v1.16b
		cmhs v16.16b, v2.16b, v16.16b
		sub v17.16b, v7.16b, v3.16b
		cmhs v17.16b, v4.16b, v17.16b
		orr v16.16b, v16.16b, v17.16b
		cmeq v17.16b, v7.16b, v5.16b
		orr v16.16b, v16.16b, v17.16b
		cmeq v17.16b, v7.16b, v6.16b
		orr v16.16b, v16.16b, v17.16b
		mvn v16.16b, v16.16b
		umov x5, v16.d[0]
		umov x6, v16.d[1]
		orr x7, x5, x6
		cbnz x7, .found_vec
		add x3, x3, 16
		sub x4, x4, 16
		b .q16
	.found_vec:
		sub x3, x3, x0
		cbnz x5, .found_lane
		add x3, x3, 8
		mov x5, x6
	.found_lane:
		rbit x5, x5
		clz x5, x5
		lsr x5, x5, 3
		add x0, x3, x5
		ret
	.b1:
		cbz x4, .all_ok
		ldrb w5, [x3]
		orr w6, w5, 0x20
		sub w6, w6, 0x61
		cmp w6, 25
		b.ls .next_b1
		sub w6, w5, 0x30
		cmp w6, 9
		b.ls .next_b1
		cmp w5, 0x2d
		b.eq .next_b1
		cmp w5, 0x5f
		b.ne .found_scalar
	.next_b1:
		add x3, x3, 1
		sub x4, x4, 1
		b .b1
	.found_scalar:
		sub x0, x3, x0
		ret
	.all_ok:
		mov x0, x1
		ret

		align 4
		// scan_toml_str_simd(x0=ptr, x1=len) -> x0=offset (0..len)
	scan_toml_str_simd: // advise:ignore prefix-stutter
		mov x3, x0
		mov x4, x1
		cmp x4, 16
		b.lo .b1
		mov w2, 0x22
		dup v0.16b, w2
		mov w2, 0x5c
		dup v1.16b, w2
		mov w2, 0x20
		dup v2.16b, w2
		mov w2, 0x7f
		dup v7.16b, w2
	.q16:
		cmp x4, 16
		b.lo .b1
		ldr q3, [x3]
		cmeq v4.16b, v3.16b, v0.16b
		cmeq v5.16b, v3.16b, v1.16b
		cmhi v6.16b, v2.16b, v3.16b
		orr v4.16b, v4.16b, v5.16b
		orr v4.16b, v4.16b, v6.16b
		cmeq v5.16b, v3.16b, v7.16b
		orr v4.16b, v4.16b, v5.16b
		umov x5, v4.d[0]
		umov x6, v4.d[1]
		orr x7, x5, x6
		cbnz x7, .found_vec
		add x3, x3, 16
		sub x4, x4, 16
		b .q16
	.found_vec:
		sub x3, x3, x0
		cbnz x5, .found_lane
		add x3, x3, 8
		mov x5, x6
	.found_lane:
		rbit x5, x5
		clz x5, x5
		lsr x5, x5, 3
		add x0, x3, x5
		ret
	.b1:
		cbz x4, .not_found
		ldrb w5, [x3]
		cmp w5, 0x20
		b.lo .found_scalar
		cmp w5, 0x22
		b.eq .found_scalar
		cmp w5, 0x5c
		b.eq .found_scalar
		cmp w5, 0x7f
		b.eq .found_scalar
		add x3, x3, 1
		sub x4, x4, 1
		b .b1
	.found_scalar:
		sub x0, x3, x0
		ret
	.not_found:
		mov x0, x1
		ret

		align 4
		// scan_lit_str_simd(x0=ptr, x1=len) -> x0=offset (0..len)
	scan_lit_str_simd: // advise:ignore prefix-stutter
		mov x3, x0
		mov x4, x1
		cmp x4, 16
		b.lo .b1
		mov w2, 0x27
		dup v0.16b, w2
		mov w2, 0x7f
		dup v1.16b, w2
		mov w2, 0x20
		dup v2.16b, w2
		mov w2, 0x09
		dup v7.16b, w2
	.q16:
		cmp x4, 16
		b.lo .b1
		ldr q3, [x3]
		cmhi v4.16b, v2.16b, v3.16b
		cmeq v5.16b, v3.16b, v7.16b
		bic v4.16b, v4.16b, v5.16b
		cmeq v5.16b, v3.16b, v0.16b
		orr v4.16b, v4.16b, v5.16b
		cmeq v6.16b, v3.16b, v1.16b
		orr v4.16b, v4.16b, v6.16b
		umov x5, v4.d[0]
		umov x6, v4.d[1]
		orr x7, x5, x6
		cbnz x7, .found_vec
		add x3, x3, 16
		sub x4, x4, 16
		b .q16
	.found_vec:
		sub x3, x3, x0
		cbnz x5, .found_lane
		add x3, x3, 8
		mov x5, x6
	.found_lane:
		rbit x5, x5
		clz x5, x5
		lsr x5, x5, 3
		add x0, x3, x5
		ret
	.b1:
		cbz x4, .not_found
		ldrb w5, [x3]
		cmp w5, 0x20
		b.hs .chk_hi
		cmp w5, 0x09
		b.ne .found_scalar
		b .next_b1
	.chk_hi:
		cmp w5, 0x27
		b.eq .found_scalar
		cmp w5, 0x7f
		b.eq .found_scalar
	.next_b1:
		add x3, x3, 1
		sub x4, x4, 1
		b .b1
	.found_scalar:
		sub x0, x3, x0
		ret
	.not_found:
		mov x0, x1
		ret

		align 4
		// copy_escape_quoted_simd(x0=dst, x1=dst_cap, x2=src, x3=src_len) -> (x0=written, x1=ok)
	copy_escape_quoted_simd:
		cbz x3, .ret_empty
		cbz x2, .ret_fail
		cbz x0, .ret_fail
		cmp x1, x3
		b.lo .ret_fail
		mov x8, x0
		cmp x3, 16
		b.lo .scalar
		cmp x1, 16
		b.lo .scalar
		mov w4, 0x22
		dup v0.16b, w4
		mov w4, 0x5c
		dup v1.16b, w4
		mov w4, 0x20
		dup v2.16b, w4
		mov w4, 0x7f
		dup v7.16b, w4
	.q16:
		cmp x3, 16
		b.lo .scalar
		cmp x1, 16
		b.lo .scalar
		ldr q3, [x2]
		str q3, [x0]
		cmeq v4.16b, v3.16b, v0.16b
		cmeq v5.16b, v3.16b, v1.16b
		cmhi v6.16b, v2.16b, v3.16b
		orr v4.16b, v4.16b, v5.16b
		orr v4.16b, v4.16b, v6.16b
		cmeq v5.16b, v3.16b, v7.16b
		orr v4.16b, v4.16b, v5.16b
		umov x4, v4.d[0]
		umov x5, v4.d[1]
		orr x6, x4, x5
		cbnz x6, .vec_esc
		add x2, x2, 16
		sub x3, x3, 16
		add x0, x0, 16
		sub x1, x1, 16
		b .q16
	.vec_esc:
		mov x7, 0
		cbnz x4, .vec_lane
		mov x7, 8
		mov x4, x5
	.vec_lane:
		rbit x4, x4
		clz x4, x4
		lsr x4, x4, 3
		add x4, x4, x7
		add x2, x2, x4
		sub x3, x3, x4
		add x0, x0, x4
		sub x1, x1, x4
		ldrb w9, [x2]
		mov w10, 0
		cmp w9, 0x22
		b.ne .ve_bs
		mov w10, 0x22
		b .ve_emit
	.ve_bs:
		cmp w9, 0x5c
		b.ne .ve_08
		mov w10, 0x5c
		b .ve_emit
	.ve_08:
		cmp w9, 0x08
		b.ne .ve_09
		mov w10, 0x62
		b .ve_emit
	.ve_09:
		cmp w9, 0x09
		b.ne .ve_0a
		mov w10, 0x74
		b .ve_emit
	.ve_0a:
		cmp w9, 0x0a
		b.ne .ve_0c
		mov w10, 0x6e
		b .ve_emit
	.ve_0c:
		cmp w9, 0x0c
		b.ne .ve_0d
		mov w10, 0x66
		b .ve_emit
	.ve_0d:
		cmp w9, 0x0d
		b.ne .ve_emit
		mov w10, 0x72
	.ve_emit:
		cbz w10, .ve_u00
		cmp x1, 2
		b.lo .ret_fail
		mov w11, 0x5c
		strb w11, [x0]
		strb w10, [x0, 1]
		add x0, x0, 2
		sub x1, x1, 2
		add x2, x2, 1
		sub x3, x3, 1
		b .q16
	.ve_u00:
		cmp x1, 6
		b.lo .ret_fail
		mov w11, 0x5c
		strb w11, [x0]
		mov w11, 0x75
		strb w11, [x0, 1]
		mov w11, 0x30
		strb w11, [x0, 2]
		strb w11, [x0, 3]
		lsr w11, w9, 4
		and w11, w11, 15
		cmp w11, 10
		b.lo .ve_hi_dig
		add w11, w11, 0x57
		b .ve_hi_st
	.ve_hi_dig:
		add w11, w11, 0x30
	.ve_hi_st:
		strb w11, [x0, 4]
		and w11, w9, 15
		cmp w11, 10
		b.lo .ve_lo_dig
		add w11, w11, 0x57
		b .ve_lo_st
	.ve_lo_dig:
		add w11, w11, 0x30
	.ve_lo_st:
		strb w11, [x0, 5]
		add x0, x0, 6
		sub x1, x1, 6
		add x2, x2, 1
		sub x3, x3, 1
		b .q16
	.scalar:
		cbz x3, .ret_ok
		ldrb w9, [x2]
		cmp w9, 0x20
		b.lo .sc_esc
		cmp w9, 0x22
		b.eq .sc_esc
		cmp w9, 0x5c
		b.eq .sc_esc
		cmp w9, 0x7f
		b.eq .sc_esc
		cbz x1, .ret_fail
		strb w9, [x0]
		add x0, x0, 1
		sub x1, x1, 1
		add x2, x2, 1
		sub x3, x3, 1
		b .scalar
	.sc_esc:
		mov w10, 0
		cmp w9, 0x22
		b.ne .sc_bs
		mov w10, 0x22
		b .sc_emit
	.sc_bs:
		cmp w9, 0x5c
		b.ne .sc_08
		mov w10, 0x5c
		b .sc_emit
	.sc_08:
		cmp w9, 0x08
		b.ne .sc_09
		mov w10, 0x62
		b .sc_emit
	.sc_09:
		cmp w9, 0x09
		b.ne .sc_0a
		mov w10, 0x74
		b .sc_emit
	.sc_0a:
		cmp w9, 0x0a
		b.ne .sc_0c
		mov w10, 0x6e
		b .sc_emit
	.sc_0c:
		cmp w9, 0x0c
		b.ne .sc_0d
		mov w10, 0x66
		b .sc_emit
	.sc_0d:
		cmp w9, 0x0d
		b.ne .sc_emit
		mov w10, 0x72
	.sc_emit:
		cbz w10, .sc_u00
		cmp x1, 2
		b.lo .ret_fail
		mov w11, 0x5c
		strb w11, [x0]
		strb w10, [x0, 1]
		add x0, x0, 2
		sub x1, x1, 2
		add x2, x2, 1
		sub x3, x3, 1
		b .scalar
	.sc_u00:
		cmp x1, 6
		b.lo .ret_fail
		mov w11, 0x5c
		strb w11, [x0]
		mov w11, 0x75
		strb w11, [x0, 1]
		mov w11, 0x30
		strb w11, [x0, 2]
		strb w11, [x0, 3]
		lsr w11, w9, 4
		and w11, w11, 15
		cmp w11, 10
		b.lo .sc_hi_dig
		add w11, w11, 0x57
		b .sc_hi_st
	.sc_hi_dig:
		add w11, w11, 0x30
	.sc_hi_st:
		strb w11, [x0, 4]
		and w11, w9, 15
		cmp w11, 10
		b.lo .sc_lo_dig
		add w11, w11, 0x57
		b .sc_lo_st
	.sc_lo_dig:
		add w11, w11, 0x30
	.sc_lo_st:
		strb w11, [x0, 5]
		add x0, x0, 6
		sub x1, x1, 6
		add x2, x2, 1
		sub x3, x3, 1
		b .scalar
	.ret_ok:
		sub x0, x0, x8
		mov x1, 1
		ret
	.ret_empty:
		mov x0, 0
		mov x1, 1
		ret
	.ret_fail:
		mov x0, 0
		mov x1, 0
		ret

	end
end

// ============================================================================
// Regions text_simd (SSE2), text_sse41 (SSE4.1), text_avx2 (AVX2) — x86-64
// ============================================================================

if_arch x86_64
	region text_simd, exec, requires=sse2, align=16

	if_abi win64_x64
		find_byte:
			push rdi
			push rsi
			sub rsp, 8
			mov rdi, rcx
			mov rsi, rdx
			mov rdx, r8
			call _find_byte_sysv
			add rsp, 8
			pop rsi
			pop rdi
			ret
		find_byte2:
			push rdi
			push rsi
			sub rsp, 8
			mov rdi, rcx
			mov rsi, rdx
			mov rdx, r8
			mov rcx, r9
			call _find_byte2_sysv
			add rsp, 8
			pop rsi
			pop rdi
			ret
		find_byte3:
			push rdi
			push rsi
			sub rsp, 8
			mov rdi, rcx
			mov rsi, rdx
			mov rdx, r8
			call _find_byte3_sysv
			add rsp, 8
			pop rsi
			pop rdi
			ret
		find_mem:
			push rdi
			push rsi
			sub rsp, 8
			mov rdi, rcx
			mov rsi, rdx
			mov rdx, r8
			call _find_mem_sysv
			add rsp, 8
			pop rsi
			pop rdi
			ret
		find_mem_raw:
			push rdi
			push rsi
			sub rsp, 8
			mov rdi, rcx
			mov rsi, rdx
			mov rdx, r8
			mov rcx, r9
			call _find_mem_raw_sysv
			add rsp, 8
			pop rsi
			pop rdi
			ret
		is_ascii:
			push rdi
			push rsi
			sub rsp, 8
			mov rdi, rcx
			mov rsi, rdx
			call _is_ascii_sysv
			add rsp, 8
			pop rsi
			pop rdi
			ret
		scan_json_str_simd: // advise:ignore prefix-stutter
		scan_json_escape_simd: // advise:ignore prefix-stutter
			push rdi
			push rsi
			sub rsp, 8
			mov rdi, rcx
			mov rsi, rdx
			call _scan_json_str_simd_sysv
			add rsp, 8
			pop rsi
			pop rdi
			ret
		skip_json_ws_simd:
			push rdi
			push rsi
			sub rsp, 8
			mov rdi, rcx
			mov rsi, rdx
			call _skip_json_ws_simd_sysv
			add rsp, 8
			pop rsi
			pop rdi
			ret
		scan_json_str_u16_simd: // advise:ignore prefix-stutter
			push rdi
			push rsi
			sub rsp, 8
			mov rdi, rcx
			mov rsi, rdx
			call _scan_json_str_u16_simd_sysv
			add rsp, 8
			pop rsi
			pop rdi
			ret
		scan_bare_key_simd: // advise:ignore prefix-stutter
			push rdi
			push rsi
			sub rsp, 8
			mov rdi, rcx
			mov rsi, rdx
			call _scan_bare_key_simd_sysv
			add rsp, 8
			pop rsi
			pop rdi
			ret
		scan_toml_str_simd: // advise:ignore prefix-stutter
			push rdi
			push rsi
			sub rsp, 8
			mov rdi, rcx
			mov rsi, rdx
			call _scan_toml_str_simd_sysv
			add rsp, 8
			pop rsi
			pop rdi
			ret
		scan_lit_str_simd: // advise:ignore prefix-stutter
			push rdi
			push rsi
			sub rsp, 8
			mov rdi, rcx
			mov rsi, rdx
			call _scan_lit_str_simd_sysv
			add rsp, 8
			pop rsi
			pop rdi
			ret
		copy_escape_quoted_simd:
			push rdi
			push rsi
			sub rsp, 8
			mov rdi, rcx
			mov rsi, rdx
			mov rdx, r8
			mov rcx, r9
			call _copy_escape_quoted_simd_sysv
			add rsp, 8
			pop rsi
			pop rdi
			ret
	end

	align 4
	if_abi win64_x64
		_find_byte_sysv:
		else
		find_byte:
	end
		movzx r9d, dl
		movd xmm0, r9d
		punpcklbw xmm0, xmm0
		punpcklwd xmm0, xmm0
		pshufd xmm0, xmm0, 0
		xor r8d, r8d
		mov rcx, rsi
	.q64:
		cmp rcx, 64
		jb .q16
		movdqu xmm1, oword [rdi + r8]
		movdqu xmm2, oword [rdi + r8 + 16]
		movdqu xmm3, oword [rdi + r8 + 32]
		movdqu xmm4, oword [rdi + r8 + 48]
		pcmpeqb xmm1, xmm0
		pcmpeqb xmm2, xmm0
		pcmpeqb xmm3, xmm0
		pcmpeqb xmm4, xmm0
		por xmm1, xmm2
		por xmm3, xmm4
		por xmm1, xmm3
		pmovmskb eax, xmm1
		test eax, eax
		jnz .q16
		add r8, 64
		sub rcx, 64
		jmp .q64
	.q16:
		cmp rcx, 16
		jb .b1
		movdqu xmm1, oword [rdi + r8]
		pcmpeqb xmm1, xmm0
		pmovmskb eax, xmm1
		test eax, eax
		jnz .found_vec
		add r8, 16
		sub rcx, 16
		jmp .q16
	.found_vec:
		bsf eax, eax
		add rax, r8
		mov edx, 1
		ret
	.b1:
		test rcx, rcx
		jz .not_found
		movzx eax, byte [rdi + r8]
		cmp eax, r9d
		je .found_scalar
		add r8, 1
		sub rcx, 1
		jmp .b1
	.found_scalar:
		mov rax, r8
		mov edx, 1
		ret
	.not_found:
		xor eax, eax
		xor edx, edx
		ret

		align 4
		if_abi win64_x64
		_find_byte2_sysv:
		else
		find_byte2:
		end
		movzx r9d, dl
		movzx r10d, cl
		movd xmm0, r9d
		punpcklbw xmm0, xmm0
		punpcklwd xmm0, xmm0
		pshufd xmm0, xmm0, 0
		movd xmm1, r10d
		punpcklbw xmm1, xmm1
		punpcklwd xmm1, xmm1
		pshufd xmm1, xmm1, 0
		xor r8d, r8d
		mov rcx, rsi
	.q32:
		cmp rcx, 32
		jb .q16
		movdqu xmm2, oword [rdi + r8]
		movdqa xmm3, xmm2
		pcmpeqb xmm2, xmm0
		pcmpeqb xmm3, xmm1
		por xmm2, xmm3
		movdqu xmm4, oword [rdi + r8 + 16]
		movdqa xmm5, xmm4
		pcmpeqb xmm4, xmm0
		pcmpeqb xmm5, xmm1
		por xmm4, xmm5
		por xmm2, xmm4
		pmovmskb eax, xmm2
		test eax, eax
		jnz .q16
		add r8, 32
		sub rcx, 32
		jmp .q32
	.q16:
		cmp rcx, 16
		jb .b1
		movdqu xmm2, oword [rdi + r8]
		movdqa xmm3, xmm2
		pcmpeqb xmm2, xmm0
		pcmpeqb xmm3, xmm1
		por xmm2, xmm3
		pmovmskb eax, xmm2
		test eax, eax
		jnz .found_vec
		add r8, 16
		sub rcx, 16
		jmp .q16
	.found_vec:
		bsf eax, eax
		add rax, r8
		mov edx, 1
		ret
	.b1:
		test rcx, rcx
		jz .not_found
		movzx eax, byte [rdi + r8]
		cmp eax, r9d
		je .found_scalar
		cmp eax, r10d
		je .found_scalar
		add r8, 1
		sub rcx, 1
		jmp .b1
	.found_scalar:
		mov rax, r8
		mov edx, 1
		ret
	.not_found:
		xor eax, eax
		xor edx, edx
		ret

		align 4
		if_abi win64_x64
		_find_byte3_sysv:
		else
		find_byte3:
		end
		movzx r9d, dl
		mov r10d, edx
		shr r10d, 8
		and r10d, 0xff
		mov r11d, edx
		shr r11d, 16
		and r11d, 0xff
		movd xmm0, r9d
		punpcklbw xmm0, xmm0
		punpcklwd xmm0, xmm0
		pshufd xmm0, xmm0, 0
		movd xmm1, r10d
		punpcklbw xmm1, xmm1
		punpcklwd xmm1, xmm1
		pshufd xmm1, xmm1, 0
		movd xmm2, r11d
		punpcklbw xmm2, xmm2
		punpcklwd xmm2, xmm2
		pshufd xmm2, xmm2, 0
		xor r8d, r8d
		mov rcx, rsi
	.q16:
		cmp rcx, 16
		jb .b1
		movdqu xmm3, oword [rdi + r8]
		movdqa xmm4, xmm3
		movdqa xmm5, xmm3
		pcmpeqb xmm3, xmm0
		pcmpeqb xmm4, xmm1
		pcmpeqb xmm5, xmm2
		por xmm3, xmm4
		por xmm3, xmm5
		pmovmskb eax, xmm3
		test eax, eax
		jnz .found_vec
		add r8, 16
		sub rcx, 16
		jmp .q16
	.found_vec:
		bsf eax, eax
		add rax, r8
		mov edx, 1
		ret
	.b1:
		test rcx, rcx
		jz .not_found
		movzx eax, byte [rdi + r8]
		cmp eax, r9d
		je .found_scalar
		cmp eax, r10d
		je .found_scalar
		cmp eax, r11d
		je .found_scalar
		add r8, 1
		sub rcx, 1
		jmp .b1
	.found_scalar:
		mov rax, r8
		mov edx, 1
		ret
	.not_found:
		xor eax, eax
		xor edx, edx
		ret

		align 4
		if_abi win64_x64
		_find_mem_sysv:
		else
		find_mem:
		end
		mov r8, qword [rdx + MemNeedle.ptr]
		mov r9, qword [rdx + MemNeedle.len]
		test r9, r9
		jz .ret_zero_ok
		cmp rsi, r9
		jb .not_found
		cmp r9, 1
		jne .multi
		movzx edx, byte [r8]
		if_abi win64_x64
			jmp _find_byte_sysv
		else
			jmp find_byte
		end
	.multi:
		mov r10d, dword [rdx + MemNeedle.rare1_off]
		mov r11d, dword [rdx + MemNeedle.rare2_off]
		movzx eax, byte [r8 + r10]
		movd xmm0, eax
		punpcklbw xmm0, xmm0
		punpcklwd xmm0, xmm0
		pshufd xmm0, xmm0, 0
		movzx eax, byte [r8 + r11]
		movd xmm1, eax
		punpcklbw xmm1, xmm1
		punpcklwd xmm1, xmm1
		pshufd xmm1, xmm1, 0
		// rem_starts = hay_len - nlen + 1 in rsi; base = rdi; cur_off = rcx = 0
		sub rsi, r9
		add rsi, 1
		xor ecx, ecx
	.q16:
		cmp rsi, 16
		jb .scalar
		lea rax, [rdi + rcx]
		movdqu xmm2, oword [rax + r10]
		movdqu xmm3, oword [rax + r11]
		pcmpeqb xmm2, xmm0
		pcmpeqb xmm3, xmm1
		pand xmm2, xmm3
		pmovmskb eax, xmm2
		test eax, eax
		jz .q16_next
	.hit_loop:
		bsf edx, eax
		add rdx, rcx
		// Verify full needle at rdi + rdx vs r8[0..r9)
		push rdi
		push rsi
		push rcx
		lea rdi, [rdi + rdx]
		xor ecx, ecx
	.vloop:
		cmp rcx, r9
		jae .vok
		movzx esi, byte [rdi + rcx]
		cmp sil, byte [r8 + rcx]
		jne .vfail
		add rcx, 1
		jmp .vloop
	.vok:
		pop rcx
		pop rsi
		pop rdi
		mov rax, rdx
		mov edx, 1
		ret
	.vfail:
		pop rcx
		pop rsi
		pop rdi
		// Clear lowest set bit of eax: eax &= eax - 1
		lea edx, [eax - 1]
		and eax, edx
		test eax, eax
		jnz .hit_loop
	.q16_next:
		add rcx, 16
		sub rsi, 16
		jmp .q16
	.scalar:
		movzx r10d, byte [r8 + r10]
		movzx r11d, byte [r8 + r11]
		// Reload offsets from xmm0/xmm1? No: scalar just checks full needle directly!
	.sloop:
		test rsi, rsi
		jz .not_found
		lea rdx, [rdi + rcx]
		xor eax, eax
	.svloop:
		cmp rax, r9
		jae .sfound
		movzx r10d, byte [rdx + rax]
		cmp r10b, byte [r8 + rax]
		jne .snext
		add rax, 1
		jmp .svloop
	.snext:
		add rcx, 1
		sub rsi, 1
		jmp .sloop
	.sfound:
		mov rax, rcx
		mov edx, 1
		ret
	.ret_zero_ok:
		xor eax, eax
		mov edx, 1
		ret
	.not_found:
		xor eax, eax
		xor edx, edx
		ret

		align 4
		if_abi win64_x64
		_find_mem_raw_sysv:
		else
		find_mem_raw:
		end
		test rcx, rcx
		jz .ret_zero_ok
		cmp rsi, rcx
		jb .not_found
		cmp rcx, 1
		jne .multi
		movzx edx, byte [rdx]
		if_abi win64_x64
			jmp _find_byte_sysv
		else
			jmp find_byte
		end
	.multi:
		sub rsp, 24
		mov qword [rsp + MemNeedle.ptr], rdx
		mov qword [rsp + MemNeedle.len], rcx
		mov dword [rsp + MemNeedle.rare1_off], 0
		lea eax, [ecx - 1]
		mov dword [rsp + MemNeedle.rare2_off], eax
		mov rdx, rsp
		if_abi win64_x64
			call _find_mem_sysv
		else
			call find_mem
		end
		add rsp, 24
		ret
	.ret_zero_ok:
		xor eax, eax
		mov edx, 1
		ret
	.not_found:
		xor eax, eax
		xor edx, edx
		ret

		align 4
		if_abi win64_x64
		_is_ascii_sysv:
		else
		is_ascii:
		end
		xor r8d, r8d
		mov rcx, rsi
		cmp rcx, 64
		jb .q16
	.q64:
		cmp rcx, 64
		jb .q16
		movdqu xmm0, oword [rdi + r8]
		movdqu xmm1, oword [rdi + r8 + 16]
		movdqu xmm2, oword [rdi + r8 + 32]
		movdqu xmm3, oword [rdi + r8 + 48]
		por xmm0, xmm1
		por xmm2, xmm3
		por xmm0, xmm2
		pmovmskb eax, xmm0
		test eax, eax
		jnz .no
		add r8, 64
		sub rcx, 64
		jmp .q64
	.q16:
		cmp rcx, 16
		jb .tail
		movdqu xmm0, oword [rdi + r8]
		pmovmskb eax, xmm0
		test eax, eax
		jnz .no
		add r8, 16
		sub rcx, 16
		jmp .q16
	.tail:
		test rcx, rcx
		jz .yes
		movzx eax, byte [rdi + r8]
		cmp eax, 0x80
		jae .no
		add r8, 1
		sub rcx, 1
		jmp .tail
	.yes:
		mov eax, 1
		ret
	.no:
		xor eax, eax
		ret

		align 4
		if_abi win64_x64
		_scan_json_str_simd_sysv:
		else
		scan_json_str_simd: // advise:ignore prefix-stutter
		scan_json_escape_simd: // advise:ignore prefix-stutter
		end
		xor r8d, r8d
		mov rcx, rsi
		cmp rcx, 16
		jb .b1
		movdqa xmm0, oword [rip + _jstr_qt_16]
		movdqa xmm1, oword [rip + _jstr_bs_16]
		movdqa xmm2, oword [rip + _jstr_ctl_16]
	.q16:
		cmp rcx, 16
		jb .b1
		movdqu xmm3, oword [rdi + r8]
		movdqa xmm4, xmm3
		pminub xmm4, xmm2
		pcmpeqb xmm4, xmm3
		movdqa xmm5, xmm3
		pcmpeqb xmm5, xmm0
		pcmpeqb xmm3, xmm1
		por xmm4, xmm5
		por xmm4, xmm3
		pmovmskb eax, xmm4
		test eax, eax
		jnz .found_vec
		add r8, 16
		sub rcx, 16
		jmp .q16
	.found_vec:
		bsf eax, eax
		add rax, r8
		ret
	.b1:
		test rcx, rcx
		jz .all_ok
		movzx eax, byte [rdi + r8]
		cmp eax, 0x20
		jb .found_scalar
		cmp eax, 0x22
		je .found_scalar
		cmp eax, 0x5c
		je .found_scalar
		add r8, 1
		sub rcx, 1
		jmp .b1
	.found_scalar:
		mov rax, r8
		ret
	.all_ok:
		mov rax, rsi
		ret

		align 4
		if_abi win64_x64
		_skip_json_ws_simd_sysv:
		else
		skip_json_ws_simd:
		end
		xor r8d, r8d
		mov rcx, rsi
		cmp rcx, 16
		jb .b1
		movdqa xmm0, oword [rip + _ws_20_16]
		movdqa xmm1, oword [rip + _ws_09_16]
		movdqa xmm2, oword [rip + _ws_0a_16]
	.q16:
		cmp rcx, 16
		jb .b1
		movdqu xmm3, oword [rdi + r8]
		movdqa xmm4, xmm3
		pcmpeqb xmm4, xmm0
		movdqa xmm5, xmm3
		pcmpeqb xmm5, xmm1
		por xmm4, xmm5
		movdqa xmm5, xmm3
		pcmpeqb xmm5, xmm2
		por xmm4, xmm5
		pcmpeqb xmm3, oword [rip + _ws_0d_16]
		por xmm4, xmm3
		pmovmskb eax, xmm4
		not eax
		and eax, 0xffff
		jnz .found_vec
		add r8, 16
		sub rcx, 16
		jmp .q16
	.found_vec:
		bsf eax, eax
		add rax, r8
		ret
	.b1:
		test rcx, rcx
		jz .all_ws
		movzx eax, byte [rdi + r8]
		cmp eax, 0x20
		je .next_b1
		cmp eax, 0x09
		je .next_b1
		cmp eax, 0x0a
		je .next_b1
		cmp eax, 0x0d
		jne .found_scalar
	.next_b1:
		add r8, 1
		sub rcx, 1
		jmp .b1
	.found_scalar:
		mov rax, r8
		ret
	.all_ws:
		mov rax, rsi
		ret

		align 4
		if_abi win64_x64
		_scan_json_str_u16_simd_sysv:
		else
		scan_json_str_u16_simd: // advise:ignore prefix-stutter
		end
		xor r8d, r8d
		mov rcx, rsi
		cmp rcx, 8
		jb .b1
		pxor xmm0, xmm0
		movdqa xmm1, oword [rip + _jstr16_ctl_16]
		movdqa xmm2, oword [rip + _jstr16_smask_16]
	.q8:
		cmp rcx, 8
		jb .b1
		movdqu xmm3, oword [rdi + r8]
		movdqa xmm4, xmm3
		psubusw xmm4, xmm1
		pcmpeqw xmm4, xmm0
		movdqa xmm5, xmm3
		pcmpeqw xmm5, oword [rip + _jstr16_qt_16]
		por xmm4, xmm5
		movdqa xmm5, xmm3
		pcmpeqw xmm5, oword [rip + _jstr16_bs_16]
		por xmm4, xmm5
		pand xmm3, xmm2
		pcmpeqw xmm3, oword [rip + _jstr16_surr_16]
		por xmm4, xmm3
		pmovmskb eax, xmm4
		test eax, eax
		jnz .found_vec
		add r8, 16
		sub rcx, 8
		jmp .q8
	.found_vec:
		bsf eax, eax
		shr eax, 1
		shr r8, 1
		add rax, r8
		ret
	.b1:
		test rcx, rcx
		jz .all_ok
		movzx eax, word [rdi + r8]
		cmp eax, 0x20
		jb .found_scalar
		cmp eax, 0x22
		je .found_scalar
		cmp eax, 0x5c
		je .found_scalar
		and eax, 0xf800
		cmp eax, 0xd800
		je .found_scalar
		add r8, 2
		sub rcx, 1
		jmp .b1
	.found_scalar:
		mov rax, r8
		shr rax, 1
		ret
	.all_ok:
		mov rax, rsi
		ret

		align 4
		if_abi win64_x64
		_scan_bare_key_simd_sysv:
		else
		scan_bare_key_simd: // advise:ignore prefix-stutter
		end
		xor r8d, r8d
		mov rcx, rsi
		cmp rcx, 16
		jb .b1
		movdqa xmm1, oword [rip + _bk_9a_16]
		movdqa xmm2, oword [rip + _bk_8a_16]
	.q16:
		cmp rcx, 16
		jb .b1
		movdqu xmm3, oword [rdi + r8]
		movdqa xmm4, xmm3
		por xmm4, oword [rip + _ws_20_16]
		paddb xmm4, oword [rip + _bk_1f_16]
		movdqa xmm5, xmm1
		pcmpgtb xmm5, xmm4
		movdqa xmm4, xmm3
		paddb xmm4, oword [rip + _bk_50_16]
		movdqa xmm0, xmm2
		pcmpgtb xmm0, xmm4
		por xmm5, xmm0
		movdqa xmm4, xmm3
		pcmpeqb xmm4, oword [rip + _bk_2d_16]
		por xmm5, xmm4
		pcmpeqb xmm3, oword [rip + _bk_5f_16]
		por xmm5, xmm3
		pmovmskb eax, xmm5
		not eax
		and eax, 0xffff
		jnz .found_vec
		add r8, 16
		sub rcx, 16
		jmp .q16
	.found_vec:
		bsf eax, eax
		add rax, r8
		ret
	.b1:
		test rcx, rcx
		jz .all_ok
		lea r9, [rip + _bare_key_lut]
	.b1_loop:
		movzx eax, byte [rdi + r8]
		cmp byte [r9 + rax], 0
		je .found_scalar
		add r8, 1
		sub rcx, 1
		jnz .b1_loop
		mov rax, rsi
		ret
	.found_scalar:
		mov rax, r8
		ret
	.all_ok:
		mov rax, rsi
		ret

		align 4
		if_abi win64_x64
		_scan_toml_str_simd_sysv:
		else
		scan_toml_str_simd: // advise:ignore prefix-stutter
		end
		xor r8d, r8d
		mov rcx, rsi
		cmp rcx, 16
		jb .b1
		movdqa xmm0, oword [rip + _jstr_qt_16]
		movdqa xmm1, oword [rip + _jstr_bs_16]
		movdqa xmm2, oword [rip + _jstr_ctl_16]
	.q16:
		cmp rcx, 16
		jb .b1
		movdqu xmm3, oword [rdi + r8]
		movdqa xmm4, xmm3
		pminub xmm4, xmm2
		pcmpeqb xmm4, xmm3
		movdqa xmm5, xmm3
		pcmpeqb xmm5, xmm0
		por xmm4, xmm5
		movdqa xmm5, xmm3
		pcmpeqb xmm5, xmm1
		por xmm4, xmm5
		pcmpeqb xmm3, oword [rip + _tstr_7f_16]
		por xmm4, xmm3
		pmovmskb eax, xmm4
		test eax, eax
		jnz .found_vec
		add r8, 16
		sub rcx, 16
		jmp .q16
	.found_vec:
		bsf eax, eax
		add rax, r8
		ret
	.b1:
		test rcx, rcx
		jz .all_ok
		movzx eax, byte [rdi + r8]
		cmp eax, 0x20
		jb .found_scalar
		cmp eax, 0x22
		je .found_scalar
		cmp eax, 0x5c
		je .found_scalar
		cmp eax, 0x7f
		je .found_scalar
		add r8, 1
		sub rcx, 1
		jmp .b1
	.found_scalar:
		mov rax, r8
		ret
	.all_ok:
		mov rax, rsi
		ret

		align 4
		if_abi win64_x64
		_scan_lit_str_simd_sysv:
		else
		scan_lit_str_simd: // advise:ignore prefix-stutter
		end
		xor r8d, r8d
		mov rcx, rsi
		cmp rcx, 16
		jb .b1
		movdqa xmm0, oword [rip + _lstr_27_16]
		movdqa xmm1, oword [rip + _tstr_7f_16]
		movdqa xmm2, oword [rip + _jstr_ctl_16]
	.q16:
		cmp rcx, 16
		jb .b1
		movdqu xmm3, oword [rdi + r8]
		movdqa xmm4, xmm3
		pminub xmm4, xmm2
		pcmpeqb xmm4, xmm3
		movdqa xmm5, xmm3
		pcmpeqb xmm5, oword [rip + _ws_09_16]
		pandn xmm5, xmm4
		movdqa xmm4, xmm3
		pcmpeqb xmm4, xmm0
		por xmm5, xmm4
		pcmpeqb xmm3, xmm1
		por xmm5, xmm3
		pmovmskb eax, xmm5
		test eax, eax
		jnz .found_vec
		add r8, 16
		sub rcx, 16
		jmp .q16
	.found_vec:
		bsf eax, eax
		add rax, r8
		ret
	.b1:
		test rcx, rcx
		jz .all_ok
		movzx eax, byte [rdi + r8]
		cmp eax, 0x20
		jae .chk_hi
		cmp eax, 0x09
		jne .found_scalar
		jmp .next_b1
	.chk_hi:
		cmp eax, 0x27
		je .found_scalar
		cmp eax, 0x7f
		je .found_scalar
	.next_b1:
		add r8, 1
		sub rcx, 1
		jmp .b1
	.found_scalar:
		mov rax, r8
		ret
	.all_ok:
		mov rax, rsi
		ret

		align 4
		if_abi win64_x64
		_copy_escape_quoted_simd_sysv:
		else
		copy_escape_quoted_simd:
		end
		test rcx, rcx
		jz .ret_empty
		test rdx, rdx
		jz .ret_fail
		test rdi, rdi
		jz .ret_fail
		cmp rsi, rcx
		jb .ret_fail
		mov r8, rdi
		cmp rcx, 16
		jb .scalar
		cmp rsi, 16
		jb .scalar
		movdqa xmm0, oword [rip + _jstr_qt_16]
		movdqa xmm1, oword [rip + _jstr_bs_16]
		movdqa xmm2, oword [rip + _jstr_ctl_16]
	.q16:
		cmp rcx, 16
		jb .scalar
		cmp rsi, 16
		jb .scalar
		movdqu xmm3, oword [rdx]
		movdqu oword [rdi], xmm3
		movdqa xmm4, xmm3
		pminub xmm4, xmm2
		pcmpeqb xmm4, xmm3
		movdqa xmm5, xmm3
		pcmpeqb xmm5, xmm0
		por xmm4, xmm5
		movdqa xmm5, xmm3
		pcmpeqb xmm5, xmm1
		por xmm4, xmm5
		pcmpeqb xmm3, oword [rip + _tstr_7f_16]
		por xmm4, xmm3
		pmovmskb eax, xmm4
		test eax, eax
		jnz .vec_esc
		add rdx, 16
		sub rcx, 16
		add rdi, 16
		sub rsi, 16
		jmp .q16
	.vec_esc:
		bsf eax, eax
		add rdx, rax
		sub rcx, rax
		add rdi, rax
		sub rsi, rax
		movzx r9d, byte [rdx]
		xor r10d, r10d
		cmp r9d, 0x22
		jne .ve_bs
		mov r10d, 0x22
		jmp .ve_emit
	.ve_bs:
		cmp r9d, 0x5c
		jne .ve_08
		mov r10d, 0x5c
		jmp .ve_emit
	.ve_08:
		cmp r9d, 0x08
		jne .ve_09
		mov r10d, 0x62
		jmp .ve_emit
	.ve_09:
		cmp r9d, 0x09
		jne .ve_0a
		mov r10d, 0x74
		jmp .ve_emit
	.ve_0a:
		cmp r9d, 0x0a
		jne .ve_0c
		mov r10d, 0x6e
		jmp .ve_emit
	.ve_0c:
		cmp r9d, 0x0c
		jne .ve_0d
		mov r10d, 0x66
		jmp .ve_emit
	.ve_0d:
		cmp r9d, 0x0d
		jne .ve_emit
		mov r10d, 0x72
	.ve_emit:
		test r10d, r10d
		jz .ve_u00
		cmp rsi, 2
		jb .ret_fail
		mov byte [rdi], 0x5c
		mov byte [rdi + 1], r10b
		add rdi, 2
		sub rsi, 2
		add rdx, 1
		sub rcx, 1
		jmp .q16
	.ve_u00:
		cmp rsi, 6
		jb .ret_fail
		mov byte [rdi], 0x5c
		mov byte [rdi + 1], 0x75
		mov byte [rdi + 2], 0x30
		mov byte [rdi + 3], 0x30
		mov r11d, r9d
		shr r11d, 4
		and r11d, 15
		cmp r11d, 10
		jb .ve_hi_dig
		add r11d, 0x57
		jmp .ve_hi_st
	.ve_hi_dig:
		add r11d, 0x30
	.ve_hi_st:
		mov byte [rdi + 4], r11b
		mov r11d, r9d
		and r11d, 15
		cmp r11d, 10
		jb .ve_lo_dig
		add r11d, 0x57
		jmp .ve_lo_st
	.ve_lo_dig:
		add r11d, 0x30
	.ve_lo_st:
		mov byte [rdi + 5], r11b
		add rdi, 6
		sub rsi, 6
		add rdx, 1
		sub rcx, 1
		jmp .q16
	.scalar:
		test rcx, rcx
		jz .ret_ok
		movzx r9d, byte [rdx]
		cmp r9d, 0x20
		jb .sc_esc
		cmp r9d, 0x22
		je .sc_esc
		cmp r9d, 0x5c
		je .sc_esc
		cmp r9d, 0x7f
		je .sc_esc
		test rsi, rsi
		jz .ret_fail
		mov byte [rdi], r9b
		add rdi, 1
		sub rsi, 1
		add rdx, 1
		sub rcx, 1
		jmp .scalar
	.sc_esc:
		xor r10d, r10d
		cmp r9d, 0x22
		jne .sc_bs
		mov r10d, 0x22
		jmp .sc_emit
	.sc_bs:
		cmp r9d, 0x5c
		jne .sc_08
		mov r10d, 0x5c
		jmp .sc_emit
	.sc_08:
		cmp r9d, 0x08
		jne .sc_09
		mov r10d, 0x62
		jmp .sc_emit
	.sc_09:
		cmp r9d, 0x09
		jne .sc_0a
		mov r10d, 0x74
		jmp .sc_emit
	.sc_0a:
		cmp r9d, 0x0a
		jne .sc_0c
		mov r10d, 0x6e
		jmp .sc_emit
	.sc_0c:
		cmp r9d, 0x0c
		jne .sc_0d
		mov r10d, 0x66
		jmp .sc_emit
	.sc_0d:
		cmp r9d, 0x0d
		jne .sc_emit
		mov r10d, 0x72
	.sc_emit:
		test r10d, r10d
		jz .sc_u00
		cmp rsi, 2
		jb .ret_fail
		mov byte [rdi], 0x5c
		mov byte [rdi + 1], r10b
		add rdi, 2
		sub rsi, 2
		add rdx, 1
		sub rcx, 1
		jmp .scalar
	.sc_u00:
		cmp rsi, 6
		jb .ret_fail
		mov byte [rdi], 0x5c
		mov byte [rdi + 1], 0x75
		mov byte [rdi + 2], 0x30
		mov byte [rdi + 3], 0x30
		mov r11d, r9d
		shr r11d, 4
		and r11d, 15
		cmp r11d, 10
		jb .sc_hi_dig
		add r11d, 0x57
		jmp .sc_hi_st
	.sc_hi_dig:
		add r11d, 0x30
	.sc_hi_st:
		mov byte [rdi + 4], r11b
		mov r11d, r9d
		and r11d, 15
		cmp r11d, 10
		jb .sc_lo_dig
		add r11d, 0x57
		jmp .sc_lo_st
	.sc_lo_dig:
		add r11d, 0x30
	.sc_lo_st:
		mov byte [rdi + 5], r11b
		add rdi, 6
		sub rsi, 6
		add rdx, 1
		sub rcx, 1
		jmp .scalar
	.ret_ok:
		mov rax, rdi
		sub rax, r8
		mov edx, 1
		ret
	.ret_empty:
		xor eax, eax
		mov edx, 1
		ret
	.ret_fail:
		xor eax, eax
		xor edx, edx
		ret
	end

	region text_sse41, exec, requires=sse41, align=16

	if_abi win64_x64
		teddy_1mask_sse41:
			push rdi
			push rsi
			sub rsp, 8
			mov rdi, rcx
			mov rsi, rdx
			mov rdx, r8
			call _teddy_1mask_sse41_sysv
			add rsp, 8
			pop rsi
			pop rdi
			ret
		teddy_2mask_sse41:
			push rdi
			push rsi
			sub rsp, 56
			movdqu oword [rsp], xmm6
			movdqu oword [rsp + 16], xmm7
			movdqu oword [rsp + 32], xmm8
			mov rdi, rcx
			mov rsi, rdx
			mov rdx, r8
			call _teddy_2mask_sse41_sysv
			movdqu xmm8, oword [rsp + 32]
			movdqu xmm7, oword [rsp + 16]
			movdqu xmm6, oword [rsp]
			add rsp, 56
			pop rsi
			pop rdi
			ret
	end

	align 4
	if_abi win64_x64
		_teddy_1mask_sse41_sysv:
		else
		teddy_1mask_sse41:
	end
		movdqu xmm0, oword [rdx]
		movdqu xmm1, oword [rdx + 16]
		movdqa xmm2, oword [rip + _mask_0f_16]
		pxor xmm5, xmm5
		xor r8d, r8d
		mov rcx, rsi
	.q16:
		cmp rcx, 16
		jb .tail
		movdqu xmm3, oword [rdi + r8]
		movdqa xmm4, xmm3
		pand xmm3, xmm2
		psrlw xmm4, 4
		pand xmm4, xmm2
		movdqa xmm5, xmm0
		pshufb xmm5, xmm3
		movdqa xmm3, xmm1
		pshufb xmm3, xmm4
		pand xmm5, xmm3
		pxor xmm4, xmm4
		pcmpeqb xmm5, xmm4
		pmovmskb eax, xmm5
		xor eax, 0xffff
		test eax, eax
		jnz .hit_vec
		add r8, 16
		sub rcx, 16
		jmp .q16
	.hit_vec:
		bsf eax, eax
		add r8, rax
		movzx eax, byte [rdi + r8]
		mov r9d, eax
		and r9d, 15
		shr eax, 4
		movzx r10d, byte [rdx + r9]
		movzx eax, byte [rdx + rax + 16]
		and eax, r10d
		mov edx, eax
		mov rax, r8
		ret
	.tail:
		test rcx, rcx
		jz .miss
		movzx eax, byte [rdi + r8]
		mov r9d, eax
		and r9d, 15
		shr eax, 4
		movzx r10d, byte [rdx + r9]
		movzx eax, byte [rdx + rax + 16]
		and eax, r10d
		test eax, eax
		jnz .hit_scalar
		add r8, 1
		sub rcx, 1
		jmp .tail
	.hit_scalar:
		mov edx, eax
		mov rax, r8
		ret
	.miss:
		xor eax, eax
		xor edx, edx
		ret

		align 4
		if_abi win64_x64
		_teddy_2mask_sse41_sysv:
		else
		teddy_2mask_sse41:
		end
		cmp rsi, 2
		jb .miss
		movdqu xmm0, oword [rdx]
		movdqu xmm1, oword [rdx + 16]
		movdqu xmm2, oword [rdx + 32]
		movdqu xmm3, oword [rdx + 48]
		movdqa xmm4, oword [rip + _mask_0f_16]
		pxor xmm8, xmm8
		xor r8d, r8d
		mov rcx, rsi
	.q16:
		cmp rcx, 17
		jb .tail
		// Byte 0 (i..i+15)
		movdqu xmm5, oword [rdi + r8]
		movdqa xmm6, xmm5
		pand xmm5, xmm4
		psrlw xmm6, 4
		pand xmm6, xmm4
		movdqa xmm7, xmm0
		pshufb xmm7, xmm5
		movdqa xmm5, xmm1
		pshufb xmm5, xmm6
		pand xmm7, xmm5
		// Byte 1 (i+1..i+16)
		movdqu xmm5, oword [rdi + r8 + 1]
		movdqa xmm6, xmm5
		pand xmm5, xmm4
		psrlw xmm6, 4
		pand xmm6, xmm4
		movdqa xmm8, xmm2
		pshufb xmm8, xmm5
		movdqa xmm5, xmm3
		pshufb xmm5, xmm6
		pand xmm8, xmm5
		pand xmm7, xmm8
		pxor xmm8, xmm8
		pcmpeqb xmm7, xmm8
		pmovmskb eax, xmm7
		xor eax, 0xffff
		test eax, eax
		jnz .hit_vec
		add r8, 16
		sub rcx, 16
		jmp .q16
	.hit_vec:
		bsf eax, eax
		add r8, rax
		movzx eax, byte [rdi + r8]
		mov r9d, eax
		and r9d, 15
		shr eax, 4
		movzx r10d, byte [rdx + r9]
		movzx eax, byte [rdx + rax + 16]
		and r10d, eax
		movzx eax, byte [rdi + r8 + 1]
		mov r9d, eax
		and r9d, 15
		shr eax, 4
		movzx r11d, byte [rdx + r9 + 32]
		movzx eax, byte [rdx + rax + 48]
		and r10d, r11d
		and r10d, eax
		mov edx, r10d
		mov rax, r8
		ret
	.tail:
		sub rcx, 1
	.tloop:
		test rcx, rcx
		jz .miss
		movzx eax, byte [rdi + r8]
		mov r9d, eax
		and r9d, 15
		shr eax, 4
		movzx r10d, byte [rdx + r9]
		movzx eax, byte [rdx + rax + 16]
		and r10d, eax
		test r10d, r10d
		jz .tnext
		movzx eax, byte [rdi + r8 + 1]
		mov r9d, eax
		and r9d, 15
		shr eax, 4
		movzx r11d, byte [rdx + r9 + 32]
		movzx eax, byte [rdx + rax + 48]
		and r10d, r11d
		and r10d, eax
		test r10d, r10d
		jnz .hit_scalar
	.tnext:
		add r8, 1
		sub rcx, 1
		jmp .tloop
	.hit_scalar:
		mov edx, r10d
		mov rax, r8
		ret
	.miss:
		xor eax, eax
		xor edx, edx
		ret
	end

	region text_avx2, exec, requires=avx2, align=16

	if_abi win64_x64
		find_byte_avx2:
			push rdi
			push rsi
			sub rsp, 8
			mov rdi, rcx
			mov rsi, rdx
			mov rdx, r8
			call _find_byte_avx2_sysv
			add rsp, 8
			pop rsi
			pop rdi
			ret
		find_byte2_avx2:
			push rdi
			push rsi
			sub rsp, 8
			mov rdi, rcx
			mov rsi, rdx
			mov rdx, r8
			mov rcx, r9
			call _find_byte2_avx2_sysv
			add rsp, 8
			pop rsi
			pop rdi
			ret
		find_byte3_avx2:
			push rdi
			push rsi
			sub rsp, 8
			mov rdi, rcx
			mov rsi, rdx
			mov rdx, r8
			call _find_byte3_avx2_sysv
			add rsp, 8
			pop rsi
			pop rdi
			ret
		find_mem_avx2:
			push rdi
			push rsi
			sub rsp, 8
			mov rdi, rcx
			mov rsi, rdx
			mov rdx, r8
			call _find_mem_avx2_sysv
			add rsp, 8
			pop rsi
			pop rdi
			ret
		find_mem_raw_avx2:
			push rdi
			push rsi
			sub rsp, 8
			mov rdi, rcx
			mov rsi, rdx
			mov rdx, r8
			mov rcx, r9
			call _find_mem_raw_avx2_sysv
			add rsp, 8
			pop rsi
			pop rdi
			ret
		teddy_1mask_avx2:
			push rdi
			push rsi
			sub rsp, 8
			mov rdi, rcx
			mov rsi, rdx
			mov rdx, r8
			call _teddy_1mask_avx2_sysv
			add rsp, 8
			pop rsi
			pop rdi
			ret
		teddy_2mask_avx2:
			push rdi
			push rsi
			sub rsp, 56
			vmovdqu oword [rsp], xmm6
			vmovdqu oword [rsp + 16], xmm7
			vmovdqu oword [rsp + 32], xmm8
			mov rdi, rcx
			mov rsi, rdx
			mov rdx, r8
			call _teddy_2mask_avx2_sysv
			vmovdqu xmm8, oword [rsp + 32]
			vmovdqu xmm7, oword [rsp + 16]
			vmovdqu xmm6, oword [rsp]
			add rsp, 56
			pop rsi
			pop rdi
			ret
		is_ascii_avx2:
			push rdi
			push rsi
			sub rsp, 8
			mov rdi, rcx
			mov rsi, rdx
			call _is_ascii_avx2_sysv
			add rsp, 8
			pop rsi
			pop rdi
			ret
		scan_json_str_avx2: // advise:ignore prefix-stutter
		scan_json_escape_avx2: // advise:ignore prefix-stutter
			push rdi
			push rsi
			sub rsp, 8
			mov rdi, rcx
			mov rsi, rdx
			call _scan_json_str_avx2_sysv
			add rsp, 8
			pop rsi
			pop rdi
			ret
		skip_json_ws_avx2:
			push rdi
			push rsi
			sub rsp, 8
			mov rdi, rcx
			mov rsi, rdx
			call _skip_json_ws_avx2_sysv
			add rsp, 8
			pop rsi
			pop rdi
			ret
		scan_json_str_u16_avx2: // advise:ignore prefix-stutter
			push rdi
			push rsi
			sub rsp, 8
			mov rdi, rcx
			mov rsi, rdx
			call _scan_json_str_u16_avx2_sysv
			add rsp, 8
			pop rsi
			pop rdi
			ret
		scan_bare_key_avx2: // advise:ignore prefix-stutter
			push rdi
			push rsi
			sub rsp, 8
			mov rdi, rcx
			mov rsi, rdx
			call _scan_bare_key_avx2_sysv
			add rsp, 8
			pop rsi
			pop rdi
			ret
		scan_toml_str_avx2: // advise:ignore prefix-stutter
			push rdi
			push rsi
			sub rsp, 8
			mov rdi, rcx
			mov rsi, rdx
			call _scan_toml_str_avx2_sysv
			add rsp, 8
			pop rsi
			pop rdi
			ret
		scan_lit_str_avx2: // advise:ignore prefix-stutter
			push rdi
			push rsi
			sub rsp, 8
			mov rdi, rcx
			mov rsi, rdx
			call _scan_lit_str_avx2_sysv
			add rsp, 8
			pop rsi
			pop rdi
			ret
		copy_escape_quoted_avx2:
			push rdi
			push rsi
			sub rsp, 8
			mov rdi, rcx
			mov rsi, rdx
			mov rdx, r8
			mov rcx, r9
			call _copy_escape_quoted_avx2_sysv
			add rsp, 8
			pop rsi
			pop rdi
			ret
	end

	align 4
	if_abi win64_x64
		_find_byte_avx2_sysv:
		else
		find_byte_avx2:
	end
		movzx r9d, dl
		vmovd xmm0, r9d
		vpbroadcastb ymm0, xmm0
		xor r8d, r8d
		mov rcx, rsi
	.q128:
		cmp rcx, 128
		jb .q32
		vmovdqu ymm1, yword [rdi + r8]
		vmovdqu ymm2, yword [rdi + r8 + 32]
		vmovdqu ymm3, yword [rdi + r8 + 64]
		vmovdqu ymm4, yword [rdi + r8 + 96]
		vpcmpeqb ymm1, ymm1, ymm0
		vpcmpeqb ymm2, ymm2, ymm0
		vpcmpeqb ymm3, ymm3, ymm0
		vpcmpeqb ymm4, ymm4, ymm0
		vpor ymm1, ymm1, ymm2
		vpor ymm3, ymm3, ymm4
		vpor ymm1, ymm1, ymm3
		vpmovmskb eax, ymm1
		test eax, eax
		jnz .q32
		add r8, 128
		sub rcx, 128
		jmp .q128
	.q32:
		cmp rcx, 32
		jb .b1
		vmovdqu ymm1, yword [rdi + r8]
		vpcmpeqb ymm1, ymm1, ymm0
		vpmovmskb eax, ymm1
		test eax, eax
		jnz .found_vec
		add r8, 32
		sub rcx, 32
		jmp .q32
	.found_vec:
		bsf eax, eax
		add rax, r8
		mov edx, 1
		vzeroupper
		ret
	.b1:
		vzeroupper
	.b1_loop:
		test rcx, rcx
		jz .not_found
		movzx eax, byte [rdi + r8]
		cmp eax, r9d
		je .found_scalar
		add r8, 1
		sub rcx, 1
		jmp .b1_loop
	.found_scalar:
		mov rax, r8
		mov edx, 1
		ret
	.not_found:
		xor eax, eax
		xor edx, edx
		ret

		align 4
		if_abi win64_x64
		_find_byte2_avx2_sysv:
		else
		find_byte2_avx2:
		end
		movzx r9d, dl
		movzx r10d, cl
		vmovd xmm0, r9d
		vpbroadcastb ymm0, xmm0
		vmovd xmm1, r10d
		vpbroadcastb ymm1, xmm1
		xor r8d, r8d
		mov rcx, rsi
	.q64:
		cmp rcx, 64
		jb .q32
		vmovdqu ymm2, yword [rdi + r8]
		vpcmpeqb ymm3, ymm2, ymm0
		vpcmpeqb ymm2, ymm2, ymm1
		vpor ymm2, ymm2, ymm3
		vmovdqu ymm4, yword [rdi + r8 + 32]
		vpcmpeqb ymm5, ymm4, ymm0
		vpcmpeqb ymm4, ymm4, ymm1
		vpor ymm4, ymm4, ymm5
		vpor ymm2, ymm2, ymm4
		vpmovmskb eax, ymm2
		test eax, eax
		jnz .q32
		add r8, 64
		sub rcx, 64
		jmp .q64
	.q32:
		cmp rcx, 32
		jb .b1
		vmovdqu ymm2, yword [rdi + r8]
		vpcmpeqb ymm3, ymm2, ymm0
		vpcmpeqb ymm2, ymm2, ymm1
		vpor ymm2, ymm2, ymm3
		vpmovmskb eax, ymm2
		test eax, eax
		jnz .found_vec
		add r8, 32
		sub rcx, 32
		jmp .q32
	.found_vec:
		bsf eax, eax
		add rax, r8
		mov edx, 1
		vzeroupper
		ret
	.b1:
		vzeroupper
	.b1_loop:
		test rcx, rcx
		jz .not_found
		movzx eax, byte [rdi + r8]
		cmp eax, r9d
		je .found_scalar
		cmp eax, r10d
		je .found_scalar
		add r8, 1
		sub rcx, 1
		jmp .b1_loop
	.found_scalar:
		mov rax, r8
		mov edx, 1
		ret
	.not_found:
		xor eax, eax
		xor edx, edx
		ret

		align 4
		if_abi win64_x64
		_find_byte3_avx2_sysv:
		else
		find_byte3_avx2:
		end
		movzx r9d, dl
		mov r10d, edx
		shr r10d, 8
		and r10d, 0xff
		mov r11d, edx
		shr r11d, 16
		and r11d, 0xff
		vmovd xmm0, r9d
		vpbroadcastb ymm0, xmm0
		vmovd xmm1, r10d
		vpbroadcastb ymm1, xmm1
		vmovd xmm2, r11d
		vpbroadcastb ymm2, xmm2
		xor r8d, r8d
		mov rcx, rsi
	.q32:
		cmp rcx, 32
		jb .b1
		vmovdqu ymm3, yword [rdi + r8]
		vpcmpeqb ymm4, ymm3, ymm0
		vpcmpeqb ymm5, ymm3, ymm1
		vpcmpeqb ymm3, ymm3, ymm2
		vpor ymm4, ymm4, ymm5
		vpor ymm3, ymm3, ymm4
		vpmovmskb eax, ymm3
		test eax, eax
		jnz .found_vec
		add r8, 32
		sub rcx, 32
		jmp .q32
	.found_vec:
		bsf eax, eax
		add rax, r8
		mov edx, 1
		vzeroupper
		ret
	.b1:
		vzeroupper
	.b1_loop:
		test rcx, rcx
		jz .not_found
		movzx eax, byte [rdi + r8]
		cmp eax, r9d
		je .found_scalar
		cmp eax, r10d
		je .found_scalar
		cmp eax, r11d
		je .found_scalar
		add r8, 1
		sub rcx, 1
		jmp .b1_loop
	.found_scalar:
		mov rax, r8
		mov edx, 1
		ret
	.not_found:
		xor eax, eax
		xor edx, edx
		ret

		align 4
		if_abi win64_x64
		_find_mem_avx2_sysv:
		else
		find_mem_avx2:
		end
		mov r8, qword [rdx + MemNeedle.ptr]
		mov r9, qword [rdx + MemNeedle.len]
		test r9, r9
		jz .ret_zero_ok
		cmp rsi, r9
		jb .not_found
		cmp r9, 1
		jne .multi
		movzx edx, byte [r8]
		if_abi win64_x64
			jmp _find_byte_avx2_sysv
		else
			jmp find_byte_avx2
		end
	.multi:
		mov r10d, dword [rdx + MemNeedle.rare1_off]
		mov r11d, dword [rdx + MemNeedle.rare2_off]
		movzx eax, byte [r8 + r10]
		vmovd xmm0, eax
		vpbroadcastb ymm0, xmm0
		movzx eax, byte [r8 + r11]
		vmovd xmm1, eax
		vpbroadcastb ymm1, xmm1
		sub rsi, r9
		add rsi, 1
		xor ecx, ecx
	.q32:
		cmp rsi, 32
		jb .scalar
		lea rax, [rdi + rcx]
		vmovdqu ymm2, yword [rax + r10]
		vmovdqu ymm3, yword [rax + r11]
		vpcmpeqb ymm2, ymm2, ymm0
		vpcmpeqb ymm3, ymm3, ymm1
		vpand ymm2, ymm2, ymm3
		vpmovmskb eax, ymm2
		test eax, eax
		jz .q32_next
	.hit_loop:
		bsf edx, eax
		add rdx, rcx
		push rdi
		push rsi
		push rcx
		lea rdi, [rdi + rdx]
		xor ecx, ecx
	.vloop:
		cmp rcx, r9
		jae .vok
		movzx esi, byte [rdi + rcx]
		cmp sil, byte [r8 + rcx]
		jne .vfail
		add rcx, 1
		jmp .vloop
	.vok:
		pop rcx
		pop rsi
		pop rdi
		mov rax, rdx
		mov edx, 1
		vzeroupper
		ret
	.vfail:
		pop rcx
		pop rsi
		pop rdi
		lea edx, [eax - 1]
		and eax, edx
		test eax, eax
		jnz .hit_loop
	.q32_next:
		add rcx, 32
		sub rsi, 32
		jmp .q32
	.scalar:
		vzeroupper
	.sloop:
		test rsi, rsi
		jz .not_found
		lea rdx, [rdi + rcx]
		xor eax, eax
	.svloop:
		cmp rax, r9
		jae .sfound
		movzx r10d, byte [rdx + rax]
		cmp r10b, byte [r8 + rax]
		jne .snext
		add rax, 1
		jmp .svloop
	.snext:
		add rcx, 1
		sub rsi, 1
		jmp .sloop
	.sfound:
		mov rax, rcx
		mov edx, 1
		ret
	.ret_zero_ok:
		xor eax, eax
		mov edx, 1
		ret
	.not_found:
		xor eax, eax
		xor edx, edx
		ret

		align 4
		if_abi win64_x64
		_find_mem_raw_avx2_sysv:
		else
		find_mem_raw_avx2:
		end
		test rcx, rcx
		jz .ret_zero_ok
		cmp rsi, rcx
		jb .not_found
		cmp rcx, 1
		jne .multi
		movzx edx, byte [rdx]
		if_abi win64_x64
			jmp _find_byte_avx2_sysv
		else
			jmp find_byte_avx2
		end
	.multi:
		sub rsp, 24
		mov qword [rsp + MemNeedle.ptr], rdx
		mov qword [rsp + MemNeedle.len], rcx
		mov dword [rsp + MemNeedle.rare1_off], 0
		lea eax, [ecx - 1]
		mov dword [rsp + MemNeedle.rare2_off], eax
		mov rdx, rsp
		if_abi win64_x64
			call _find_mem_avx2_sysv
		else
			call find_mem_avx2
		end
		add rsp, 24
		ret
	.ret_zero_ok:
		xor eax, eax
		mov edx, 1
		ret
	.not_found:
		xor eax, eax
		xor edx, edx
		ret

		align 4
		if_abi win64_x64
		_teddy_1mask_avx2_sysv:
		else
		teddy_1mask_avx2:
		end
		vbroadcasti128 ymm0, oword [rdx]
		vbroadcasti128 ymm1, oword [rdx + 16]
		vbroadcasti128 ymm2, oword [rip + _mask_0f_16]
		vpxor ymm5, ymm5, ymm5
		xor r8d, r8d
		mov rcx, rsi
	.q32:
		cmp rcx, 32
		jb .tail
		vmovdqu ymm3, yword [rdi + r8]
		vpand ymm4, ymm3, ymm2
		vpsrlw ymm3, ymm3, 4
		vpand ymm3, ymm3, ymm2
		vpshufb ymm4, ymm0, ymm4
		vpshufb ymm3, ymm1, ymm3
		vpand ymm4, ymm4, ymm3
		vpcmpeqb ymm4, ymm4, ymm5
		vpmovmskb eax, ymm4
		not eax
		test eax, eax
		jnz .hit_vec
		add r8, 32
		sub rcx, 32
		jmp .q32
	.hit_vec:
		bsf eax, eax
		add r8, rax
		movzx eax, byte [rdi + r8]
		mov r9d, eax
		and r9d, 15
		shr eax, 4
		movzx r10d, byte [rdx + r9]
		movzx eax, byte [rdx + rax + 16]
		and eax, r10d
		mov edx, eax
		mov rax, r8
		vzeroupper
		ret
	.tail:
		vzeroupper
	.tloop:
		test rcx, rcx
		jz .miss
		movzx eax, byte [rdi + r8]
		mov r9d, eax
		and r9d, 15
		shr eax, 4
		movzx r10d, byte [rdx + r9]
		movzx eax, byte [rdx + rax + 16]
		and eax, r10d
		test eax, eax
		jnz .hit_scalar
		add r8, 1
		sub rcx, 1
		jmp .tloop
	.hit_scalar:
		mov edx, eax
		mov rax, r8
		ret
	.miss:
		xor eax, eax
		xor edx, edx
		ret

		align 4
		if_abi win64_x64
		_teddy_2mask_avx2_sysv:
		else
		teddy_2mask_avx2:
		end
		cmp rsi, 2
		jb .miss
		vbroadcasti128 ymm0, oword [rdx]
		vbroadcasti128 ymm1, oword [rdx + 16]
		vbroadcasti128 ymm2, oword [rdx + 32]
		vbroadcasti128 ymm3, oword [rdx + 48]
		vbroadcasti128 ymm4, oword [rip + _mask_0f_16]
		vpxor ymm8, ymm8, ymm8
		xor r8d, r8d
		mov rcx, rsi
	.q32:
		cmp rcx, 33
		jb .tail
		// Byte 0 (i..i+31)
		vmovdqu ymm5, yword [rdi + r8]
		vpand ymm6, ymm5, ymm4
		vpsrlw ymm5, ymm5, 4
		vpand ymm5, ymm5, ymm4
		vpshufb ymm6, ymm0, ymm6
		vpshufb ymm5, ymm1, ymm5
		vpand ymm7, ymm6, ymm5
		// Byte 1 (i+1..i+32) — zero cross-lane shift bugs, strictly in-bounds!
		vmovdqu ymm5, yword [rdi + r8 + 1]
		vpand ymm6, ymm5, ymm4
		vpsrlw ymm5, ymm5, 4
		vpand ymm5, ymm5, ymm4
		vpshufb ymm6, ymm2, ymm6
		vpshufb ymm5, ymm3, ymm5
		vpand ymm6, ymm6, ymm5
		vpand ymm7, ymm7, ymm6
		vpcmpeqb ymm7, ymm7, ymm8
		vpmovmskb eax, ymm7
		not eax
		test eax, eax
		jnz .hit_vec
		add r8, 32
		sub rcx, 32
		jmp .q32
	.hit_vec:
		bsf eax, eax
		add r8, rax
		movzx eax, byte [rdi + r8]
		mov r9d, eax
		and r9d, 15
		shr eax, 4
		movzx r10d, byte [rdx + r9]
		movzx eax, byte [rdx + rax + 16]
		and r10d, eax
		movzx eax, byte [rdi + r8 + 1]
		mov r9d, eax
		and r9d, 15
		shr eax, 4
		movzx r11d, byte [rdx + r9 + 32]
		movzx eax, byte [rdx + rax + 48]
		and r10d, r11d
		and r10d, eax
		mov edx, r10d
		mov rax, r8
		vzeroupper
		ret
	.tail:
		vzeroupper
		sub rcx, 1
	.tloop:
		test rcx, rcx
		jz .miss
		movzx eax, byte [rdi + r8]
		mov r9d, eax
		and r9d, 15
		shr eax, 4
		movzx r10d, byte [rdx + r9]
		movzx eax, byte [rdx + rax + 16]
		and r10d, eax
		test r10d, r10d
		jz .tnext
		movzx eax, byte [rdi + r8 + 1]
		mov r9d, eax
		and r9d, 15
		shr eax, 4
		movzx r11d, byte [rdx + r9 + 32]
		movzx eax, byte [rdx + rax + 48]
		and r10d, r11d
		and r10d, eax
		test r10d, r10d
		jnz .hit_scalar
	.tnext:
		add r8, 1
		sub rcx, 1
		jmp .tloop
	.hit_scalar:
		mov edx, r10d
		mov rax, r8
		ret
	.miss:
		xor eax, eax
		xor edx, edx
		ret

		align 4
		if_abi win64_x64
		_is_ascii_avx2_sysv:
		else
		is_ascii_avx2:
		end
		xor r8d, r8d
		mov rcx, rsi
		cmp rcx, 128
		jb .q32
	.q128:
		cmp rcx, 128
		jb .q32
		vmovdqu ymm0, yword [rdi + r8]
		vmovdqu ymm1, yword [rdi + r8 + 32]
		vmovdqu ymm2, yword [rdi + r8 + 64]
		vmovdqu ymm3, yword [rdi + r8 + 96]
		vpor ymm0, ymm0, ymm1
		vpor ymm2, ymm2, ymm3
		vpor ymm0, ymm0, ymm2
		vpmovmskb eax, ymm0
		test eax, eax
		jnz .no_vzu
		add r8, 128
		sub rcx, 128
		jmp .q128
	.q32:
		cmp rcx, 32
		jb .b1
		vmovdqu ymm0, yword [rdi + r8]
		vpmovmskb eax, ymm0
		test eax, eax
		jnz .no_vzu
		add r8, 32
		sub rcx, 32
		jmp .q32
	.no_vzu:
		vzeroupper
		xor eax, eax
		ret
	.b1:
		vzeroupper
	.b1_loop:
		test rcx, rcx
		jz .yes
		movzx eax, byte [rdi + r8]
		cmp eax, 0x80
		jae .no
		add r8, 1
		sub rcx, 1
		jmp .b1_loop
	.yes:
		mov eax, 1
		ret
	.no:
		xor eax, eax
		ret

		align 4
		if_abi win64_x64
		_scan_json_str_avx2_sysv:
		else
		scan_json_str_avx2: // advise:ignore prefix-stutter
		scan_json_escape_avx2: // advise:ignore prefix-stutter
		end
		xor r8d, r8d
		mov rcx, rsi
		cmp rcx, 32
		jb .b1
		vbroadcasti128 ymm0, oword [rip + _jstr_qt_16]
		vbroadcasti128 ymm1, oword [rip + _jstr_bs_16]
		vbroadcasti128 ymm2, oword [rip + _jstr_ctl_16]
	.q32:
		cmp rcx, 32
		jb .tail
		vmovdqu ymm3, yword [rdi + r8]
		vpminub ymm4, ymm3, ymm2
		vpcmpeqb ymm4, ymm4, ymm3
		vpcmpeqb ymm5, ymm3, ymm0
		vpcmpeqb ymm3, ymm3, ymm1
		vpor ymm4, ymm4, ymm5
		vpor ymm4, ymm4, ymm3
		vpmovmskb eax, ymm4
		test eax, eax
		jnz .found_vec
		add r8, 32
		sub rcx, 32
		jmp .q32
	.found_vec:
		bsf eax, eax
		add rax, r8
		vzeroupper
		ret
	.tail:
		vzeroupper
	.b1:
		test rcx, rcx
		jz .all_ok
		movzx eax, byte [rdi + r8]
		cmp eax, 0x20
		jb .found_scalar
		cmp eax, 0x22
		je .found_scalar
		cmp eax, 0x5c
		je .found_scalar
		add r8, 1
		sub rcx, 1
		jmp .b1
	.found_scalar:
		mov rax, r8
		ret
	.all_ok:
		mov rax, rsi
		ret

		align 4
		if_abi win64_x64
		_skip_json_ws_avx2_sysv:
		else
		skip_json_ws_avx2:
		end
		xor r8d, r8d
		mov rcx, rsi
		cmp rcx, 32
		jb .b1
		vbroadcasti128 ymm0, oword [rip + _ws_20_16]
		vbroadcasti128 ymm1, oword [rip + _ws_09_16]
		vbroadcasti128 ymm2, oword [rip + _ws_0a_16]
	.q32:
		cmp rcx, 32
		jb .tail
		vmovdqu ymm3, yword [rdi + r8]
		vpcmpeqb ymm4, ymm3, ymm0
		vpcmpeqb ymm5, ymm3, ymm1
		vpor ymm4, ymm4, ymm5
		vpcmpeqb ymm5, ymm3, ymm2
		vpor ymm4, ymm4, ymm5
		vpcmpeqb ymm5, ymm3, yword [rip + _ws_0d_32]
		vpor ymm4, ymm4, ymm5
		vpmovmskb eax, ymm4
		not eax
		test eax, eax
		jnz .found_vec
		add r8, 32
		sub rcx, 32
		jmp .q32
	.found_vec:
		bsf eax, eax
		add rax, r8
		vzeroupper
		ret
	.tail:
		vzeroupper
	.b1:
		test rcx, rcx
		jz .all_ws
		movzx eax, byte [rdi + r8]
		cmp eax, 0x20
		je .next_b1
		cmp eax, 0x09
		je .next_b1
		cmp eax, 0x0a
		je .next_b1
		cmp eax, 0x0d
		jne .found_scalar
	.next_b1:
		add r8, 1
		sub rcx, 1
		jmp .b1
	.found_scalar:
		mov rax, r8
		ret
	.all_ws:
		mov rax, rsi
		ret

		align 4
		if_abi win64_x64
		_scan_json_str_u16_avx2_sysv:
		else
		scan_json_str_u16_avx2: // advise:ignore prefix-stutter
		end
		xor r8d, r8d
		mov rcx, rsi
		cmp rcx, 16
		jb .b1
		vpxor ymm0, ymm0, ymm0
		vbroadcasti128 ymm1, oword [rip + _jstr16_ctl_16]
		vbroadcasti128 ymm2, oword [rip + _jstr16_smask_16]
	.q16:
		cmp rcx, 16
		jb .tail
		vmovdqu ymm3, yword [rdi + r8]
		vpsubusw ymm4, ymm3, ymm1
		vpcmpeqw ymm4, ymm4, ymm0
		vpcmpeqw ymm5, ymm3, yword [rip + _jstr16_qt_32]
		vpor ymm4, ymm4, ymm5
		vpcmpeqw ymm5, ymm3, yword [rip + _jstr16_bs_32]
		vpor ymm4, ymm4, ymm5
		vpand ymm3, ymm3, ymm2
		vpcmpeqw ymm3, ymm3, yword [rip + _jstr16_surr_32]
		vpor ymm4, ymm4, ymm3
		vpmovmskb eax, ymm4
		test eax, eax
		jnz .found_vec
		add r8, 32
		sub rcx, 16
		jmp .q16
	.found_vec:
		bsf eax, eax
		shr eax, 1
		shr r8, 1
		add rax, r8
		vzeroupper
		ret
	.tail:
		vzeroupper
	.b1:
		test rcx, rcx
		jz .all_ok
		movzx eax, word [rdi + r8]
		cmp eax, 0x20
		jb .found_scalar
		cmp eax, 0x22
		je .found_scalar
		cmp eax, 0x5c
		je .found_scalar
		and eax, 0xf800
		cmp eax, 0xd800
		je .found_scalar
		add r8, 2
		sub rcx, 1
		jmp .b1
	.found_scalar:
		mov rax, r8
		shr rax, 1
		ret
	.all_ok:
		mov rax, rsi
		ret

		align 4
		if_abi win64_x64
		_scan_bare_key_avx2_sysv:
		else
		scan_bare_key_avx2: // advise:ignore prefix-stutter
		end
		xor r8d, r8d
		mov rcx, rsi
		cmp rcx, 32
		jb .b1
		vbroadcasti128 ymm0, oword [rip + _bk_9a_16]
		vbroadcasti128 ymm1, oword [rip + _bk_8a_16]
		vbroadcasti128 ymm2, oword [rip + _ws_20_16]
	.q32:
		cmp rcx, 32
		jb .tail
		vmovdqu ymm3, yword [rdi + r8]
		vpor ymm4, ymm3, ymm2
		vpaddb ymm4, ymm4, yword [rip + _bk_1f_32]
		vpcmpgtb ymm4, ymm0, ymm4
		vpaddb ymm5, ymm3, yword [rip + _bk_50_32]
		vpcmpgtb ymm5, ymm1, ymm5
		vpor ymm4, ymm4, ymm5
		vpcmpeqb ymm5, ymm3, yword [rip + _bk_2d_32]
		vpor ymm4, ymm4, ymm5
		vpcmpeqb ymm5, ymm3, yword [rip + _bk_5f_32]
		vpor ymm4, ymm4, ymm5
		vpmovmskb eax, ymm4
		not eax
		test eax, eax
		jnz .found_vec
		add r8, 32
		sub rcx, 32
		jmp .q32
	.found_vec:
		bsf eax, eax
		add rax, r8
		vzeroupper
		ret
	.tail:
		vzeroupper
	.b1:
		test rcx, rcx
		jz .all_ok
		lea r9, [rip + _bare_key_lut]
	.b1_loop:
		movzx eax, byte [rdi + r8]
		cmp byte [r9 + rax], 0
		je .found_scalar
		add r8, 1
		sub rcx, 1
		jnz .b1_loop
		mov rax, rsi
		ret
	.found_scalar:
		mov rax, r8
		ret
	.all_ok:
		mov rax, rsi
		ret

		align 4
		if_abi win64_x64
		_scan_toml_str_avx2_sysv:
		else
		scan_toml_str_avx2: // advise:ignore prefix-stutter
		end
		xor r8d, r8d
		mov rcx, rsi
		cmp rcx, 32
		jb .b1
		vbroadcasti128 ymm0, oword [rip + _jstr_qt_16]
		vbroadcasti128 ymm1, oword [rip + _jstr_bs_16]
		vbroadcasti128 ymm2, oword [rip + _jstr_ctl_16]
	.q32:
		cmp rcx, 32
		jb .tail
		vmovdqu ymm3, yword [rdi + r8]
		vpminub ymm4, ymm3, ymm2
		vpcmpeqb ymm4, ymm4, ymm3
		vpcmpeqb ymm5, ymm3, ymm0
		vpor ymm4, ymm4, ymm5
		vpcmpeqb ymm5, ymm3, ymm1
		vpor ymm4, ymm4, ymm5
		vpcmpeqb ymm5, ymm3, yword [rip + _tstr_7f_32]
		vpor ymm4, ymm4, ymm5
		vpmovmskb eax, ymm4
		test eax, eax
		jnz .found_vec
		add r8, 32
		sub rcx, 32
		jmp .q32
	.found_vec:
		bsf eax, eax
		add rax, r8
		vzeroupper
		ret
	.tail:
		vzeroupper
	.b1:
		test rcx, rcx
		jz .all_ok
		movzx eax, byte [rdi + r8]
		cmp eax, 0x20
		jb .found_scalar
		cmp eax, 0x22
		je .found_scalar
		cmp eax, 0x5c
		je .found_scalar
		cmp eax, 0x7f
		je .found_scalar
		add r8, 1
		sub rcx, 1
		jmp .b1
	.found_scalar:
		mov rax, r8
		ret
	.all_ok:
		mov rax, rsi
		ret

		align 4
		if_abi win64_x64
		_scan_lit_str_avx2_sysv:
		else
		scan_lit_str_avx2: // advise:ignore prefix-stutter
		end
		xor r8d, r8d
		mov rcx, rsi
		cmp rcx, 32
		jb .b1
		vbroadcasti128 ymm0, oword [rip + _lstr_27_16]
		vbroadcasti128 ymm1, oword [rip + _tstr_7f_16]
		vbroadcasti128 ymm2, oword [rip + _jstr_ctl_16]
	.q32:
		cmp rcx, 32
		jb .tail
		vmovdqu ymm3, yword [rdi + r8]
		vpminub ymm4, ymm3, ymm2
		vpcmpeqb ymm4, ymm4, ymm3
		vpcmpeqb ymm5, ymm3, yword [rip + _ws_09_32]
		vpandn ymm4, ymm5, ymm4
		vpcmpeqb ymm5, ymm3, ymm0
		vpor ymm4, ymm4, ymm5
		vpcmpeqb ymm5, ymm3, ymm1
		vpor ymm4, ymm4, ymm5
		vpmovmskb eax, ymm4
		test eax, eax
		jnz .found_vec
		add r8, 32
		sub rcx, 32
		jmp .q32
	.found_vec:
		bsf eax, eax
		add rax, r8
		vzeroupper
		ret
	.tail:
		vzeroupper
	.b1:
		test rcx, rcx
		jz .all_ok
		movzx eax, byte [rdi + r8]
		cmp eax, 0x20
		jae .chk_hi
		cmp eax, 0x09
		jne .found_scalar
		jmp .next_b1
	.chk_hi:
		cmp eax, 0x27
		je .found_scalar
		cmp eax, 0x7f
		je .found_scalar
	.next_b1:
		add r8, 1
		sub rcx, 1
		jmp .b1
	.found_scalar:
		mov rax, r8
		ret
	.all_ok:
		mov rax, rsi
		ret

		align 4
		if_abi win64_x64
		_copy_escape_quoted_avx2_sysv:
		else
		copy_escape_quoted_avx2:
		end
		test rcx, rcx
		jz .ret_empty
		test rdx, rdx
		jz .ret_fail
		test rdi, rdi
		jz .ret_fail
		cmp rsi, rcx
		jb .ret_fail
		mov r8, rdi
		cmp rcx, 32
		jb .scalar
		cmp rsi, 32
		jb .scalar
		vbroadcasti128 ymm0, oword [rip + _jstr_qt_16]
		vbroadcasti128 ymm1, oword [rip + _jstr_bs_16]
		vbroadcasti128 ymm2, oword [rip + _jstr_ctl_16]
	.q32:
		cmp rcx, 32
		jb .tail_vzu
		cmp rsi, 32
		jb .tail_vzu
		vmovdqu ymm3, yword [rdx]
		vmovdqu yword [rdi], ymm3
		vpminub ymm4, ymm3, ymm2
		vpcmpeqb ymm4, ymm4, ymm3
		vpcmpeqb ymm5, ymm3, ymm0
		vpor ymm4, ymm4, ymm5
		vpcmpeqb ymm5, ymm3, ymm1
		vpor ymm4, ymm4, ymm5
		vpcmpeqb ymm5, ymm3, yword [rip + _tstr_7f_32]
		vpor ymm4, ymm4, ymm5
		vpmovmskb eax, ymm4
		test eax, eax
		jnz .vec_esc
		add rdx, 32
		sub rcx, 32
		add rdi, 32
		sub rsi, 32
		jmp .q32
	.vec_esc:
		bsf eax, eax
		add rdx, rax
		sub rcx, rax
		add rdi, rax
		sub rsi, rax
		movzx r9d, byte [rdx]
		xor r10d, r10d
		cmp r9d, 0x22
		jne .ve_bs
		mov r10d, 0x22
		jmp .ve_emit
	.ve_bs:
		cmp r9d, 0x5c
		jne .ve_08
		mov r10d, 0x5c
		jmp .ve_emit
	.ve_08:
		cmp r9d, 0x08
		jne .ve_09
		mov r10d, 0x62
		jmp .ve_emit
	.ve_09:
		cmp r9d, 0x09
		jne .ve_0a
		mov r10d, 0x74
		jmp .ve_emit
	.ve_0a:
		cmp r9d, 0x0a
		jne .ve_0c
		mov r10d, 0x6e
		jmp .ve_emit
	.ve_0c:
		cmp r9d, 0x0c
		jne .ve_0d
		mov r10d, 0x66
		jmp .ve_emit
	.ve_0d:
		cmp r9d, 0x0d
		jne .ve_emit
		mov r10d, 0x72
	.ve_emit:
		test r10d, r10d
		jz .ve_u00
		cmp rsi, 2
		jb .ret_fail_vzu
		mov byte [rdi], 0x5c
		mov byte [rdi + 1], r10b
		add rdi, 2
		sub rsi, 2
		add rdx, 1
		sub rcx, 1
		jmp .q32
	.ve_u00:
		cmp rsi, 6
		jb .ret_fail_vzu
		mov byte [rdi], 0x5c
		mov byte [rdi + 1], 0x75
		mov byte [rdi + 2], 0x30
		mov byte [rdi + 3], 0x30
		mov r11d, r9d
		shr r11d, 4
		and r11d, 15
		cmp r11d, 10
		jb .ve_hi_dig
		add r11d, 0x57
		jmp .ve_hi_st
	.ve_hi_dig:
		add r11d, 0x30
	.ve_hi_st:
		mov byte [rdi + 4], r11b
		mov r11d, r9d
		and r11d, 15
		cmp r11d, 10
		jb .ve_lo_dig
		add r11d, 0x57
		jmp .ve_lo_st
	.ve_lo_dig:
		add r11d, 0x30
	.ve_lo_st:
		mov byte [rdi + 5], r11b
		add rdi, 6
		sub rsi, 6
		add rdx, 1
		sub rcx, 1
		jmp .q32
	.tail_vzu:
		vzeroupper
	.scalar:
		test rcx, rcx
		jz .ret_ok
		movzx r9d, byte [rdx]
		cmp r9d, 0x20
		jb .sc_esc
		cmp r9d, 0x22
		je .sc_esc
		cmp r9d, 0x5c
		je .sc_esc
		cmp r9d, 0x7f
		je .sc_esc
		test rsi, rsi
		jz .ret_fail
		mov byte [rdi], r9b
		add rdi, 1
		sub rsi, 1
		add rdx, 1
		sub rcx, 1
		jmp .scalar
	.sc_esc:
		xor r10d, r10d
		cmp r9d, 0x22
		jne .sc_bs
		mov r10d, 0x22
		jmp .sc_emit
	.sc_bs:
		cmp r9d, 0x5c
		jne .sc_08
		mov r10d, 0x5c
		jmp .sc_emit
	.sc_08:
		cmp r9d, 0x08
		jne .sc_09
		mov r10d, 0x62
		jmp .sc_emit
	.sc_09:
		cmp r9d, 0x09
		jne .sc_0a
		mov r10d, 0x74
		jmp .sc_emit
	.sc_0a:
		cmp r9d, 0x0a
		jne .sc_0c
		mov r10d, 0x6e
		jmp .sc_emit
	.sc_0c:
		cmp r9d, 0x0c
		jne .sc_0d
		mov r10d, 0x66
		jmp .sc_emit
	.sc_0d:
		cmp r9d, 0x0d
		jne .sc_emit
		mov r10d, 0x72
	.sc_emit:
		test r10d, r10d
		jz .sc_u00
		cmp rsi, 2
		jb .ret_fail
		mov byte [rdi], 0x5c
		mov byte [rdi + 1], r10b
		add rdi, 2
		sub rsi, 2
		add rdx, 1
		sub rcx, 1
		jmp .scalar
	.sc_u00:
		cmp rsi, 6
		jb .ret_fail
		mov byte [rdi], 0x5c
		mov byte [rdi + 1], 0x75
		mov byte [rdi + 2], 0x30
		mov byte [rdi + 3], 0x30
		mov r11d, r9d
		shr r11d, 4
		and r11d, 15
		cmp r11d, 10
		jb .sc_hi_dig
		add r11d, 0x57
		jmp .sc_hi_st
	.sc_hi_dig:
		add r11d, 0x30
	.sc_hi_st:
		mov byte [rdi + 4], r11b
		mov r11d, r9d
		and r11d, 15
		cmp r11d, 10
		jb .sc_lo_dig
		add r11d, 0x57
		jmp .sc_lo_st
	.sc_lo_dig:
		add r11d, 0x30
	.sc_lo_st:
		mov byte [rdi + 5], r11b
		add rdi, 6
		sub rsi, 6
		add rdx, 1
		sub rcx, 1
		jmp .scalar
	.ret_ok:
		mov rax, rdi
		sub rax, r8
		mov edx, 1
		ret
	.ret_empty:
		xor eax, eax
		mov edx, 1
		ret
	.ret_fail_vzu:
		vzeroupper
	.ret_fail:
		xor eax, eax
		xor edx, edx
		ret
	end
end
