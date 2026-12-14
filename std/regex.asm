// std/regex.asm — Layer 1: Freestanding Multi-Engine Meta-Regex Library (Rust regex-automata inspired)
// Dependencies: Layer 1 only (std/mem.asm, std/simd/scan.asm). Zero OS, zero syscalls, zero hidden allocation.
// Emits 0 bytes on import, GP-only scalar (zero FP/SIMD in core; pluggable SIMD prefilters via RegexConfig),
// pin-safe (preserves r15/x28/x18), full 6-ABI compatibility (all public APIs <= 4 args), zero artificial caps.
//
// Engines (selected automatically by Meta Strategy):
//   0. SIMD Literal / Multi-Literal Prefilters (find_byte{1,2,3}, rare-byte find_mem, 8-bucket Slim Teddy)
//   1. Forward Hybrid Lazy DFA (ordered-set leftmost-first truncation, 1-byte match delay, power-of-2 ByteClasses,
//      self-looping DFA state acceleration, bounded-budget eviction)
//   2. Reverse Hybrid Lazy DFA (anchored greedy earliest-start scan bounded to [start_idx .. match_end])
//   3. Windowed Non-Recursive Sparse-Set PikeVM (strict O(n*m) worst-case — 100% ReDoS-proof)
//
// Callers emitting `regex.text` must also emit `mem.text`, `scan.rodata`, and `scan.text`
// (and optionally `scan.text_simd` / `scan.text_sse41` / `scan.text_avx2` when wiring SIMD prefilters).

module_version 1, 0, 0

import "regex/types.asm" as typ
import "regex/compile.asm" as comp
import "regex/exec.asm" as exec

// ---- Public Constants & Types ----
RE_FLAG_I          = typ.RE_FLAG_I
RE_FLAG_M          = typ.RE_FLAG_M
RE_FLAG_S          = typ.RE_FLAG_S
RE_FLAG_ANCHORED   = typ.RE_FLAG_ANCHORED
RE_FLAG_LATIN1     = typ.RE_FLAG_LATIN1
RE_FLAG_NO_UNICODE = typ.RE_FLAG_NO_UNICODE

RE_OK              = typ.RE_OK
RE_ERR_SYNTAX      = typ.RE_ERR_SYNTAX
RE_ERR_OOM         = typ.RE_ERR_OOM
RE_ERR_FUEL        = typ.RE_ERR_FUEL
RE_ERR_BAD_ARG     = typ.RE_ERR_BAD_ARG

struct RegexConfig, layout=c
	alloc_ctx:     u64
	alloc_fn:      u64
	realloc_fn:    u64
	free_fn:       u64
	find_byte_fn:  u64
	find_byte2_fn: u64
	find_byte3_fn: u64
	find_mem_fn:   u64
	teddy1_fn:     u64
	teddy2_fn:     u64
end
assert RegexConfig.SIZE == typ.RegexConfig.SIZE

struct RegexInput, layout=c
	hay:       u64
	hay_len:   u64
	start_idx: u64
	flags:     u32
	pad0:      u32
	fuel:      u64
end
assert RegexInput.SIZE == typ.RegexInput.SIZE

struct RegexMatch, layout=c
	start:   u64
	end_off: u64
	status:  i64
end
assert RegexMatch.SIZE == typ.RegexMatch.SIZE

// ---- Hydro FFI Surface ----
// hydro: const RE_FLAG_I: u32 = 1
// hydro: const RE_FLAG_M: u32 = 2
// hydro: const RE_FLAG_S: u32 = 4
// hydro: const RE_FLAG_ANCHORED: u32 = 8
// hydro: const RE_FLAG_LATIN1: u32 = 16
// hydro: const RE_FLAG_NO_UNICODE: u32 = 32
// hydro: const RE_OK: i64 = 0
// hydro: const RE_ERR_SYNTAX: i64 = 1
// hydro: const RE_ERR_OOM: i64 = 2
// hydro: const RE_ERR_FUEL: i64 = 3
// hydro: const RE_ERR_BAD_ARG: i64 = 4
// hydro: function config_init(cfg: *u8, ctx: u64, alloc_fn: u64, free_fn: u64)
// hydro: function config_set_realloc(cfg: *u8, realloc_fn: u64)
// hydro: function config_set_find_bytes(cfg: *u8, f1: u64, f2: u64, f3: u64)
// hydro: function config_set_find_multi(cfg: *u8, fmem: u64, t1: u64, t2: u64)
// hydro: function compile(cfg: *const u8, pat: *const u8, pat_len: usize, flags: u32): (*u8, i64)
// hydro: function destroy(re: *u8)
// hydro: function num_captures(re: *const u8): u32
// hydro: function cache_new(re: *const u8, dfa_budget_bytes: usize): *u8
// hydro: function cache_free(cache: *u8)
// hydro: function is_match(re: *const u8, cache: *u8, inp: *u8): i64
// hydro: function find(re: *const u8, cache: *u8, inp: *u8, out: *u8): i64
// hydro: function captures(re: *const u8, cache: *u8, inp: *u8, out_slots: *i64): i64

// ---- Public Zero-Byte Function Aliases ----
alias config_init           = comp.config_init
alias config_set_realloc    = comp.config_set_realloc
alias config_set_find_bytes = comp.config_set_find_bytes
alias config_set_find_multi = comp.config_set_find_multi
alias compile               = comp.compile
alias destroy               = comp.destroy
alias num_captures          = comp.num_captures

alias cache_new             = exec.cache_new
alias cache_free            = exec.cache_free
alias is_match              = exec.is_match
alias find                  = exec.find
alias captures              = exec.captures

region rodata, align=16
	emit exec.rodata
end

region text, align=16
	emit comp.text
	emit exec.text
end
