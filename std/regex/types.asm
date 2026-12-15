// std/regex/types.asm — Layer 0: Shared Constants & Struct Layouts for std/regex
// Dependencies: std/simd/scan.asm (Layer 0 structs only; 0 bytes emitted on import)
// Regions: none (pure Layer 0)

module_version 1, 0, 0

// ---- Compile & Input Flags ----
RE_FLAG_I          = 1     // case-insensitive
RE_FLAG_M          = 2     // multiline (^ / $ match around '\n')
RE_FLAG_S          = 4     // dotAll ('.' matches '\n' and '\r')
RE_FLAG_ANCHORED   = 8     // anchored at start_idx (sticky /y)
RE_FLAG_LATIN1     = 16    // 1-byte Latin-1 encoding (default 0 = UTF-8)
RE_FLAG_NO_UNICODE = 32    // ASCII-only classes even in UTF-8 mode

// ---- Status Codes ----
enum ReStatus
	OK = 0
	ERR_SYNTAX
	ERR_OOM
	ERR_FUEL
	ERR_BAD_ARG
end

RE_OK          = ReStatus.OK
RE_ERR_SYNTAX  = ReStatus.ERR_SYNTAX
RE_ERR_OOM     = ReStatus.ERR_OOM
RE_ERR_FUEL    = ReStatus.ERR_FUEL
RE_ERR_BAD_ARG = ReStatus.ERR_BAD_ARG

// ---- Internal NFA Opcodes ----
enum NfaOp
	BYTE = 0           // aux = lo | (hi << 8); out1 = next
	BITSET             // aux = bitset_idx in re.bitsets (32B each); out1 = next
	SPLIT              // out1 = high-priority branch, out2 = low-priority branch
	LOOK               // aux = LookKind.*; out1 = next
	CAP_START          // aux = slot_idx (2*g); out1 = next
	CAP_END            // aux = slot_idx (2*g+1); out1 = next
	CLEAR_CAPS         // aux = slot_lo | (slot_hi << 16); out1 = next
	MATCH              // accepting state
end

// ---- Look-Assertion Kinds (NFA_LOOK.aux) ----
enum LookKind
	SOI = 0            // start of input (pos == 0)
	EOI                // end of input (pos == hay_len)
	BOL_M              // pos == 0 or hay[pos-1] == '\n'
	EOL_M              // pos == hay_len or hay[pos] == '\n'
	WB                 // ASCII word boundary \b
	NWB                // non-word boundary \B
end

// ---- Prefilter Kinds ----
enum PrefKind
	NONE = 0
	EXACT_BYTE1        // whole pattern is 1 exact byte (b0)
	EXACT_MEM          // whole pattern is 1 exact literal (MemNeedle)
	EXACT_TEDDY        // whole pattern is literal alternation (TeddyTable + lit list)
	PREFIX_BYTE        // required 1-byte prefix -> anchored DFA verify
	PREFIX_MEM         // required >=2-byte prefix (MemNeedle) -> anchored DFA verify
	PREFIX_TEDDY       // required multi-literal prefix (TeddyTable) -> anchored DFA verify
	EXACT_SUFFIX_MEM   // whole pattern is literal alternation with common suffix (MemNeedle + lit list)
end

// ---- DFA State ID Bit Layout (u32, pre-multiplied by stride) ----
// State 0 = DEAD (sid == 0), State 1 = UNKNOWN (sid == stride), State >= 2 = cached DFA states
DFA_MATCH_BIT = 0x80000000
DFA_ACCEL_BIT = 0x40000000
DFA_SPEC_MASK = 0xC0000000
DFA_ID_MASK   = 0x3FFFFFFF

// ---- Public Layer-0 Structs ----

// Pluggable allocator + optional SIMD prefilter vtable (80 bytes)
struct RegexConfig, layout=c
	alloc_ctx:     u64   // +0   opaque caller context
	alloc_fn:      u64   // +8   fn(ctx: u64, size: usize) -> *u8
	realloc_fn:    u64   // +16  optional fn(ctx: u64, ptr: *u8, old_sz: usize, new_sz: usize) -> *u8 (0 -> alloc+copy+free)
	free_fn:       u64   // +24  fn(ctx: u64, ptr: *u8, size: usize)
	find_byte_fn:  u64   // +32  fn(ptr, len, b0) -> (idx, ok)
	find_byte2_fn: u64   // +40  fn(ptr, len, b0, b1) -> (idx, ok)
	find_byte3_fn: u64   // +48  fn(ptr, len, packed_b012) -> (idx, ok)
	find_mem_fn:   u64   // +56  fn(hay, hay_len, nd) -> (idx, ok)
	teddy1_fn:     u64   // +64  fn(hay, hay_len, tbl) -> (off, mask)
	teddy2_fn:     u64   // +72  fn(hay, hay_len, tbl) -> (off, mask)
end
assert RegexConfig.SIZE == 80

// Search input descriptor (40 bytes)
struct RegexInput, layout=c
	hay:       u64       // +0   haystack pointer
	hay_len:   u64       // +8   haystack byte length
	start_idx: u64       // +16  start byte offset (0 <= start_idx <= hay_len)
	flags:     u32       // +24  0 or RE_FLAG_ANCHORED
	pad0:      u32       // +28
	fuel:      u64       // +32  optional step budget (0 = unlimited; updated on return)
end
assert RegexInput.SIZE == 40

// Match span result (24 bytes)
struct RegexMatch, layout=c
	start:   u64          // +0   match start byte offset
	end_off: u64          // +8   match end byte offset
	status:  i64          // +16  1=match, 0=no match, -1=RE_ERR_FUEL, -2=RE_ERR_OOM
end
assert RegexMatch.SIZE == 24

// ---- Internal Structs ----

// 16-byte flat Thompson NFA instruction
struct NfaState, layout=c
	op:   u8             // +0   NFA_*
	pad0: u8             // +1
	pad1: u16            // +2
	aux:  u32            // +4   op-specific payload
	out1: u32            // +8   primary target state ID (0xFFFFFFFF = none)
	out2: u32            // +12  secondary target state ID (for NFA_SPLIT)
end
assert NfaState.SIZE == 16
NFA_NONE = 0xFFFFFFFF

// Literal entry for Teddy exact/prefix alternation (16 bytes)
struct LitEntry, layout=c
	off:    u32          // +0   offset into re.lit_arena
	len:    u32          // +4   byte length
	bucket: u32          // +8   assigned Teddy bucket (0..7)
	pad0:   u32          // +12
end
assert LitEntry.SIZE == 16

// Immutable compiled Regex object (512 bytes)
struct RegexObj, layout=c
	cfg:            u8[80]   // +0   copy of RegexConfig
	flags:          u32      // +80  compile flags
	num_caps:       u32      // +84  total capture groups (incl. group 0)
	nfa_ptr:        u64      // +88  *NfaState forward NFA
	nfa_len:        u32      // +96  number of forward NFA states
	nfa_cap:        u32      // +100 allocated capacity
	fwd_start:      u32      // +104 anchored forward start state
	fwd_unanch:     u32      // +108 unanchored forward start state (with .*? prefix)
	rev_ptr:        u64      // +112 *NfaState reverse NFA (compiled lazily or at compile)
	rev_len:        u32      // +120 number of reverse NFA states
	rev_start:      u32      // +124 anchored reverse start state
	bitsets_ptr:    u64      // +128 *[4]u64 (32B per 256-bit byte class)
	bitsets_len:    u32      // +136
	bitsets_cap:    u32      // +140
	num_classes:    u32      // +144 K (1..256); CLASS_EOI = K
	stride:         u32      // +148 next_pow2(K + 1)
	stride_shift:   u32      // +152 log2(stride)
	has_look:       u32      // +156 bitmask: bit0=word_bound, bit1=bol_eol
	pref_kind:      u32      // +160 PREF_*
	pref_byte:      u32      // +164 byte for *_BYTE; min_len|(max_len<<16) for EXACT_SUFFIX_MEM; min_len|(w_off<<16) for EXACT_TEDDY
	pref_use_2mask: u32      // +168 1 if all Teddy lits have len >= 2
	lit_count:      u32      // +172 number of LitEntry items
	lit_entries:    u64      // +176 *LitEntry
	lit_arena:      u64      // +184 *u8 raw literal bytes
	lit_arena_len:  u32      // +192
	lit_arena_cap:  u32      // +196
	needle:         u8[24]   // +200 MemNeedle (for PREF_EXACT_MEM / PREF_PREFIX_MEM)
	teddy:          u8[64]   // +224 TeddyTable (for PREF_*_TEDDY)
	byte_class:     u8[256]  // +288 maps byte 0..255 -> class 0..K-1
	// Total = 288 + 256 = 544 bytes
end
assert RegexObj.SIZE == 544

// DFA State Acceleration entry (8 bytes per cached state)
struct DfaAccel, layout=c
	count: u8            // +0   0 = not checked/not accel, 1..3 = accel byte count, 255 = unaccelerable
	b0:    u8            // +1
	b1:    u8            // +2
	b2:    u8            // +3
	loops: u32           // +4   self-loop counter (triggers accel detection at >= 4)
end
assert DfaAccel.SIZE == 8

// Cached DFA state descriptor (16 bytes per cached state)
struct DfaStateMeta, layout=c
	ids_off:    u32      // +0   offset into state_ids u32 pool
	ids_len:    u32      // +4   number of ordered NFA IDs
	prev_flags: u32      // +8   bit0=prev_word, bit1=prev_lf, bit2=is_soi, bit3=is_match
	hash:       u32      // +12  FNV-1a hash of (prev_flags & 7, ordered NFA IDs)
end
assert DfaStateMeta.SIZE == 16

// Single Lazy DFA Cache Instance (Forward OR Reverse, 128 bytes)
struct LazyDfa, layout=c
	trans:         u64      // +0   *u32 transition table [max_states * stride]
	meta:          u64      // +8   *DfaStateMeta [max_states]
	accel:         u64      // +16  *DfaAccel [max_states]
	hash_tbl:      u64      // +24  *u32 open-addressed hash table -> state_idx (0 = empty)
	hash_cap:      u32      // +32  power-of-2 hash table capacity
	max_states:    u32      // +36  max cached states before flush
	state_count:   u32      // +40  allocated states (starts at 2: 0=DEAD, 1=UNKNOWN)
	flush_count:   u32      // +44  flushes performed in current search
	ids_pool:      u64      // +48  *u32 pool storing ordered NFA state lists
	ids_len:       u32      // +56
	ids_cap:       u32      // +60
	start_anch:    u32[8]   // +64  8 anchored start states indexed by (soi<<2)|(lf<<1)|word
	start_unanch:  u32[8]   // +96  8 unanchored start states
end
assert LazyDfa.SIZE == 128

// Reusable Mutable Search Cache (holds Forward DFA, Reverse DFA, and PikeVM scratch, 384 bytes)
struct RegexCacheObj, layout=c
	re:             u64      // +0   *RegexObj back-pointer
	fwd:            u8[128]  // +8   LazyDfa (Forward)
	rev:            u8[128]  // +136 LazyDfa (Reverse)
	// Shared scratch for epsilon closure & PikeVM (grown on demand, zero artificial caps)
	vis_gen:        u64      // +264 *u32 [max(nfa_len, rev_len)] generation sparse set
	vis_cap:        u32      // +272
	cur_gen:        u32      // +276
	eps_stk:        u64      // +280 *u32 explicit non-recursive DFS stack
	eps_cap:        u32      // +288
	tmp_ids_cap:    u32      // +292
	tmp_ids:        u64      // +296 *u32 ordered NFA ID scratch
	// PikeVM thread buffers (2 * nfa_len entries, allocated lazily when PikeVM runs)
	pike_cur_ids:   u64      // +304 *u32
	pike_nxt_ids:   u64      // +312 *u32
	pike_cur_slots: u64      // +320 *i64 [nfa_len * 2 * num_caps]
	pike_nxt_slots: u64      // +328 *i64 [nfa_len * 2 * num_caps]
	pike_eps_stk:   u64      // +336 *u32 (pairs: state_id, slot_row)
	pike_eps_cap:   u32      // +344
	pike_alloc_n:   u32      // +348 allocated nfa_len for pike buffers
	dfa_budget:     u64      // +352 bytes budget per DFA
	pad0:           u64      // +360
	// Total = 368 bytes
end
assert RegexCacheObj.SIZE == 368
