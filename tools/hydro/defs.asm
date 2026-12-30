// tools/hydro/defs.asm — Frozen data structures, constants, and module contracts (0 bytes emitted)
// Pure portable Sapphire assembly definitions shared across all Hydro compiler modules.

// ---- Memory & Table Growth Parameters (no arbitrary ceilings; grow dynamically) ----
ARENA_SLAB_INIT = 1024 * 1024           // 1 MiB initial bump arena slab
ARENA_SLAB_MIN  = 4 * 1024 * 1024       // 4 MiB minimum chained bump slab
OUT_INIT_CAP    = 256 * 1024            // 256 KiB initial output .asm text buffer
TOK_INIT_CAP    = 16384                 // 16K initial tokens (1 MiB; doubles on demand)
DIR_INIT_CAP    = 64                    // initial page-directory entries (doubles on demand)
NODE_PAGE_SHIFT = 12                    // 4096 AstNodes/page (256 KiB, pointer-stable)
NODE_PAGE_CNT   = 4096
NODE_PAGE_MASK  = 4095
NODE_PAGE_BYTES = 4096 * 64
TYPE_PAGE_SHIFT = 10                    // 1024 TypeDescs/page (32 KiB, pointer-stable)
TYPE_PAGE_CNT   = 1024
TYPE_PAGE_MASK  = 1023
TYPE_PAGE_BYTES = 1024 * 32
SYM_PAGE_SHIFT  = 11                    // 2048 Syms/page (128 KiB, pointer-stable)
SYM_PAGE_CNT    = 2048
SYM_PAGE_MASK   = 2047
SYM_PAGE_BYTES  = 2048 * 64
SYM_HT_BUCKETS  = 2048                  // power-of-two symbol hash table buckets
SYM_HT_MASK     = 2047                  // SYM_HT_BUCKETS - 1
SCOPE_INIT_CAP  = 256                   // initial lexical scope stack entries (doubles on demand)
INC_INIT_CAP    = 16                    // initial -I/--include directory entries (doubles on demand)
SCOPE_CLOSED    = 0xffffffff            // u32 sentinel for closed/module-member Sym.scope
MAX_PARSE_DEPTH = 128                   // stack-safety recursion guard for pathological nesting
IMPORT_PATH_BYTES = 4032                // resolver scratch including the trailing NUL
MAX_IMPORT_DEPTH = 64                   // stack-safety guard for pathological import chains

// ---- Toolchain Version Constants (matches root version.toml) ----
HYDRO_VER_MAJOR  = 0
HYDRO_VER_MINOR  = 3
HYDRO_VER_PATCH  = 0
STDLIB_VER_MAJOR = 1
STDLIB_VER_MINOR = 1
STDLIB_VER_PATCH = 0

// ---- Command Modes ----
CMD_COMPILE     = 0
CMD_LEX         = 1
CMD_PARSE       = 2
CMD_CHECK       = 3
CMD_VERSION     = 4
CMD_TEST        = 5
CMD_API         = 6

// ---- Target ABI Modes (for emitted .asm metadata / const if target.abi) ----
ABI_PORTABLE    = 0
ABI_AAPCS64     = 1
ABI_SYSV_X64    = 2
ABI_DARWIN_A64  = 3
ABI_WIN64_X64   = 4
ABI_WIN64_A64   = 5
ABI_DARWIN_X64  = 6

// ---- Module Cache Entry Kinds & Provenance Records ----
MOD_KIND_ASM    = 0
MOD_KIND_HYDRO  = 1

struct ModCacheEntry, layout=c
	path_ptr:   u64     // +0   normalized resolved path (NUL-terminated)
	path_len:   u64     // +8   byte length of path_ptr
	mod_sym:    u64     // +16  canonical SYMK_MODULE Sym ID
	in_prog:    u64     // +24  1 while loading (cycle guard), 0 when ready, IFACE_PENDING when adopted but not yet reached
	packed_ver: u64     // +32  (1<<48)|(maj<<32)|(min<<16)|pat, or 0 if unversioned
	kind:       u64     // +40  MOD_KIND_ASM (0) or MOD_KIND_HYDRO (1)
	hash_ptr:   u64     // +48  SourceDigest* (BLAKE3-256 of raw bytes once settled), 0 for shadow probes
	target_abi: u64     // +56  ABI mode this cache entry was loaded under (0 = ABI_PORTABLE)
end
assert ModCacheEntry.SIZE == 64

// ---- Per-compilation module interface cache (embedded hosts only) ----
// The cache is a dedicated State whose tables hold only imported module interfaces.
// A workspace adopts a copy as the prefix of its own tables; its entries stay
// IFACE_PENDING until the workspace's own import order first reaches them.
IFACE_PENDING = 2

struct IfaceMeta, layout=c
	sym_lo:  u64    // first Sym ID allocated while this module was loaded
	sym_hi:  u64    // Sym count when its load completed
	edges:   u64    // IfaceEdge* in load order
	tail:    u64
end
assert IfaceMeta.SIZE == 32

struct IfaceEdge, layout=c
	next:    u64
	alias:   u64    // importer-side SYMK_MODULE Sym ID bound to the child
	child:   u64    // 0-based mod_cache index
	height:  u64    // longest replay path starting at the child
end
assert IfaceEdge.SIZE == 32

struct ProvEntry, layout=c
	path_ptr:   u64     // +0   canonical logical path pointer
	path_len:   u32     // +8   canonical logical path length
	kind:       u32     // +12  MOD_KIND_ASM (0) or MOD_KIND_HYDRO (1)
	packed_ver: u64     // +16  packed M.m.p (0 = 0.0.0)
	hash_ptr:   u64     // +24  pointer to 32-byte BLAKE3-256 digest
end
assert ProvEntry.SIZE == 32

MAX_INL_DEPTH = 2
MAX_INL_VARS  = 16
INL_BUDGET    = 48
INL_MAX_AUTO_SITES = 32
INL_NONE      = 0
INL_EXPR      = 1
INL_STMTS     = 2

// ---- Active Inline Call Frame (256 bytes, power-of-two: idx << 8) ----
struct InlFrame, layout=c
	fn_id:    u64       // +0   inlined NK_FUNC_DECL node ID
	ret_lbl:  u64       // +8   inline exit label ID (.L<ret_lbl>) for INL_STMTS
	mod_sym:  u64       // +16  caller's root SYMK_MODULE alias for cross-module cold calls (0 if intra-module)
	orig_mod: u64       // +24  original module SYMK_MODULE tag on callee's AstNode.d (for same-module check)
	var_cnt:  u64       // +32  active params + locals count (0..16)
	is_void:  u64       // +40  1 if callee returns void, else 0
	sym:      u32[16]   // +48  64 bytes: callee param/local Sym IDs
	kind:     u8[16]    // +112 16 bytes: 1=imm, 2=r_sK, 3=frame.e<val>, 4=frame.l<val>
	val:      u64[16]   // +128 128 bytes: imm / reg_idx / e_slot / l_slot
end
assert InlFrame.SIZE == 256

// Import digests are deferred: source_ptr/source_len name the exact retained
// bytes until interop.settle_digests hashes them into content and clears
// source_ptr. Workspace arenas never free or mutate import sources.
struct SourceDigest, layout=c
	content: u8[32]
	interface_key: u8[32]
	source_ptr: u64
	source_len: u64
end

struct Graph, layout=c
	enabled: u64
	executable: u64
	directory: ptr
	bypass: u64
	explain: u64
	prune: u64
	binary: ptr
	host_path: ptr
	entry_name: ptr
	report: ptr
	optimization: ptr
	symbols: ptr
	cwd: ptr
	base: ptr
	output: ptr
	edges: ptr
	nodes: ptr
	current: ptr
	compiled: u64
	reused: u64
	compiler: ptr
	temp_suffix: ptr
	surface_start: ptr
	refresh: ptr
	prov_scratch: ptr
	closure: ptr
	generation: u64
	has_assembly: u64
	tool_digest: u8[32]
	config: u8[32]
end

// ---- Global Compiler State (pinned in `state` @ sysv_x64:r15, aapcs64:x28) ----
struct State, layout=c
    arena_cur:       u64
    arena_end:       u64
    src_path:        u64
    src_ptr:         u64
    src_len:         u64
    out_path:        u64
    out_buf:         u64
    out_len:         u64
    out_cap:         u64
    toks:            u64
    tok_cnt:         u64
    tok_cap:         u64
    tok_pos:         u64
    nodes:           u64    // pointer to AstNode page-pointer directory
    node_cnt:        u64
    node_cap:        u64    // allocated AstNode slots (pages * NODE_PAGE_CNT)
    node_page_cap:   u64    // capacity of `nodes` page directory (in u64 entries)
    types:           u64    // pointer to TypeDesc page-pointer directory
    type_cnt:        u64
    type_cap:        u64    // allocated TypeDesc slots (pages * TYPE_PAGE_CNT)
    type_page_cap:   u64    // capacity of `types` page directory (in u64 entries)
    syms:            u64    // pointer to Sym page-pointer directory
    sym_cnt:         u64
    sym_cap:         u64    // allocated Sym slots (pages * SYM_PAGE_CNT)
    sym_page_cap:    u64    // capacity of `syms` page directory (in u64 entries)
    root_node:       u64
    err_cnt:         u64
    next_lbl:        u64
    target_abi:      u64
    cmd_mode:        u64
    parse_depth:     u64
    cur_fn_node:     u64
    cur_scope:       u64
    loop_depth:      u64
    cur_ret_lbl:     u64
    cur_brk_lbl:     u64
    cur_cnt_lbl:     u64
    sym_ht:          u64
    scope_starts:    u64
    scope_cap:       u64
    ty_const_u8_ptr: u64
    slot_reg_tbl:    u64
    slot_cap:        u64
    slot_scratch:    u64
    slot_scratch_cap: u64
    std_dir:         u64
    inc_dirs:        u64
    inc_len:         u64
    inc_cap:         u64
    last_import_path: u64
    mod_cache:       u64
    mod_cache_cnt:   u64
    mod_cache_cap:   u64
    import_depth:    u64
    cur_ns_sym:      u64
    reproducible:    u64
    inl_depth:       u64
    inl_frames:      u8[512]
    cur_vdepth:      u64
    last_loc_line:   u64
    defer_depth:     u64
    defer_loop_base: u64
    defer_nodes:     u64
    defer_cnt:       u64
    defer_cap:       u64
    pin_head:        u64
    json_mode:       u64
    last_err_line:   u64
    last_err_msg:    u64
    filter_str:      u64
    cur_fn_has_jt:   u64
    jt_head:         u64
    jt_tail:         u64
    jt_cnt:          u64
    flow_init_ptr:   u64
    flow_init_cap:   u64
    flow_term:       u64
    allow_ret2:      u64
    cur_fn_n_fprom:  u64
    src_base_ptr:    u64
    sym_ht_cap:      u64
    sym_ht_cnt:      u64
    type_ht_ptr:     u64
    type_ht_cap:     u64
    type_ht_cnt:     u64
    mod_ht_ptr:      u64
    mod_ht_cap:      u64
    imp_cache_ptr:   u64
    imp_cache_cap:   u64
    imp_cache_cnt:   u64
    shadow_probe:    u64
    cur_fn_xargs_max: u64  // max u64 pack entries for >6-param calls in current function
    dep_path:        u64   // -MF <path> Make depfile output path (0 = disabled)
    dep_target:      u64   // -MT <target> override Make depfile target name (0 = use out_path)
    plan_path:       u64   // --plan <path> deterministic JSON compile plan output (0 = disabled)
    graph:           u64   // Graph for graph compilation only
    parent_depth:    u64   // accessible ancestors above the invocation directory
    pkg_manifests:   u64   // cached parsed PkgManifest linked list head
    imp_chain:       u64   // active import chain linked list head (for diagnostics)
    reexp_seq:       u64   // per-module counter for synthetic export-from import aliases
    priv_mods:       u64   // per-module private top-level symbol table (for export-from diagnostics)
    // ---- Milestone 3: Live-value e<depth> allocator, machine contracts & span bounds ----
    cur_fn_e_reg_tbl:     u64   // u8[64] mapping e<depth> -> reg_id (0..10) or 0xff (stack spill)
    cur_fn_e_spill_cnt:   u64   // actual number of spilled e<depth> temps in current function
    cur_fn_has_stack_max: u64   // 1 if function declared `stack_max <N>`
    cur_fn_stack_max:     u64   // declared max stack bytes
    cur_fn_has_spills_max: u64  // 1 if function declared `spills <N>`
    cur_fn_spills_max:    u64   // declared max spill count
    cur_fn_calls_none:    u64   // 1 if function declared `calls none`
    cur_fn_allocs_none:   u64   // 1 if function declared `allocations none`
    cur_fn_syscalls_none: u64   // 1 if function declared `syscalls none`
    cur_fn_trusted:       u64   // 1 if function declared `trusted`
    cur_fn_live_mask:     u64   // bitmask of GP regs (0..10) occupied by promoted locals/params
    bounds_env_ptr:       u64   // dynamic array of proven span bounds facts in sema
    bounds_env_len:       u64   // active count of proven span bounds facts
    bounds_env_cap:       u64   // allocated capacity of bounds_env_ptr
    // ---- Milestone 1 (2.0 completion): In-process frontend & workspace ownership ----
    host_state:           u64   // saved Sapphire State* when embedded (0 = standalone CLI)
    embedded_mode:        u64   // 1 when invoked in-process (never call sys.exit)
    slab_head:            u64   // tracked mmap_anon slab list head for clean teardown
    last_err_file:        u64   // exact source file of first diagnostic (including imports)
    fatal_err:            u64   // 1 on non-exiting OOM / overflow in embedded mode
    diag_suppressed:      u64   // 1 to suppress raw stderr writes (host captures last_err_*)
    // ---- Per-compilation module interface cache ----
    iface_image:          u64   // host-owned cache State (0 = no reuse)
    iface_building:       u64   // 1 when this State is the cache itself
    iface_disabled:       u64   // cache: 1 after any diagnostic while loading (never reused again)
    iface_cur_idx:        u64   // cache: 1-based mod_cache index being loaded (0 = top level)
    iface_meta:           u64   // cache: IfaceMeta[] parallel to mod_cache (read-only once loaded)
    iface_meta_cap:       u64
    iface_adopted:        u64   // workspace: tables were seeded from the cache
    iface_cfg_set:        u64   // cache: target and resolution settings are fixed for its lifetime
	iface_tokens:         u64   // lazily allocated chains of immutable token streams
	reg_local_start:      u64   // first symbol in current function's register-local scope
end

// ---- In-Process Frontend Request / Result (caller-owned) ----
struct HydroCompileReq, layout=c
    src_path:       u64     // +0  source file path cstr
    src_ptr:        u64     // +8  immutable source snapshot bytes
    src_len:        u64     // +16 immutable source snapshot length
    target_abi:     u64     // +24 defs.ABI_*
    cmd_mode:       u64     // +32 defs.CMD_*
    reproducible:   u64     // +40 1 = reproducible output
    std_dir:        u64     // +48 stdlib dir cstr or 0
    inc_dirs:       u64     // +56 pointer to array of include dir cstrs or 0
    inc_len:        u64     // +64 number of include dirs
    parent_depth:   u64     // +72 accessible parent directory depth
    embedded_mode:  u64     // +80 1 = in-process embedded mode
    diag_suppressed: u64    // +88 1 = capture diagnostics in result instead of fd 2
    stop_after_sema: u64    // +96 1 = stop after sema (for graph/check/api callers)
end
assert HydroCompileReq.SIZE == 104

struct HydroCompileRes, layout=c
    ok:             u64     // +0  1 = success, 0 = error
    root_node:      u64     // +8  parsed module root AstNode id
    out_ptr:        u64     // +16 emitted output buffer pointer (or 0)
    out_len:        u64     // +24 emitted output byte length
    err_cnt:        u64     // +32 diagnostic error count
    err_file:       u64     // +40 first error file cstr (or 0)
    err_line:       u64     // +48 first error 1-based line
    err_msg:        u64     // +56 first error message cstr (or 0)
    mod_cache:      u64     // +64 ModCacheEntry* array for transitive dep extraction
    mod_cache_cnt:  u64     // +72 number of ModCacheEntry items
    fatal_err:      u64     // +80 1 if OOM/overflow occurred
end
assert HydroCompileRes.SIZE == 88

// ---- Token (64 bytes, power-of-two: idx << 6) ----
struct Token, layout=c
    kind:        u32    // TK_*
    sub:         u32    // KW_* when kind == TK_KW, else 0
    line:        u32    // 1-based line number
    col:         u32    // 1-based column number
    len:         u32    // byte length of slice
    flags:       u32    // TFLG_*
    ptr:         u64    // pointer into source buffer (or raw payload start)
    val:         u64    // parsed integer/char value for TK_INT
    _pad0:       u64
    _pad1:       u64
    _pad2:       u64
end
assert Token.SIZE == 64

TFLG_NEWLINE    = 1     // token was preceded by a newline
TFLG_OVERFLOW   = 2     // integer literal overflowed u64

// ---- Token Kinds ----
TK_EOF          = 0
TK_IDENT        = 1
TK_KW           = 2
TK_INT          = 3
TK_STR          = 4
TK_RAW          = 5     // [=[ ... ]=] raw payload
TK_LPAREN       = 6     // (
TK_RPAREN       = 7     // )
TK_LBRACK       = 8     // [
TK_RBRACK       = 9     // ]
TK_LBRACE       = 10    // {
TK_RBRACE       = 11    // }
TK_COMMA        = 12    // ,
TK_SEMI         = 13    // ;
TK_COLON        = 14    // :
TK_DOT          = 15    // .
TK_DOT_STAR     = 16    // .*
TK_DOT_DOT      = 17    // ..
TK_DOT_DOT_LT   = 18    // ..<
TK_AT           = 19    // @
TK_PLUS         = 20    // +
TK_MINUS        = 21    // -
TK_STAR         = 22    // *
TK_SLASH        = 23    // /
TK_PERCENT      = 24    // %
TK_AMP          = 25    // &
TK_PIPE         = 26    // |
TK_CARET        = 27    // ^
TK_TILDE        = 28    // ~
TK_SHL          = 29    // <<
TK_SHR          = 30    // >>
TK_EQ           = 31    // =
TK_EQEQ         = 32    // ==
TK_NEQ          = 33    // ~=
TK_LT           = 34    // <
TK_LE           = 35    // <=
TK_GT           = 36    // >
TK_GE           = 37    // >=
TK_PLUS_EQ      = 38    // +=
TK_MINUS_EQ     = 39    // -=
TK_STAR_EQ      = 40    // *=
TK_AMP_EQ       = 41    // &=
TK_PIPE_EQ      = 42    // |=
TK_CARET_EQ     = 43    // ^=
TK_SHL_EQ       = 44    // <<=
TK_SHR_EQ       = 45    // >>=
TK_FLOAT        = 46    // decimal float literal (val = f64 bits, _pad0 = f32 bits)
TK_SLASH_EQ     = 47    // /=
TK_INVALID      = 48

// ---- All 34 Reserved Keywords (docs/hydro-language.md §2) ----
KW_NONE         = 0
KW_AND          = 1
KW_AS           = 2
KW_ASM          = 3
KW_BREAK        = 4
KW_CONST        = 5
KW_CONTINUE     = 6
KW_DO           = 7
KW_ELSE         = 8
KW_ELSEIF       = 9
KW_EMIT         = 10
KW_END          = 11
KW_ENUM         = 12
KW_EXPORT       = 13
KW_EXTERN       = 14
KW_FALSE        = 15
KW_FOR          = 16
KW_FUNCTION     = 17
KW_IF           = 18
KW_IMPORT       = 19
KW_IN           = 20
KW_LOCAL        = 21
KW_MATCH        = 22
KW_NIL          = 23
KW_NOT          = 24
KW_OR           = 25
KW_PIN          = 26
KW_REGION       = 27
KW_RETURN       = 28
KW_SHADER       = 29
KW_STRUCT       = 30
KW_THEN         = 31
KW_TRUE         = 32
KW_WHEN         = 33
KW_WHILE        = 34

// ---- AST Node (64 bytes, power-of-two: idx << 6; node ID 0 = none) ----
struct AstNode, layout=c
    kind:        u32    // NK_*
    op:          u32    // OP_* / TK_* / sub-kind
    flags:       u32    // NFLG_*
    line:        u32    // source line
    type_id:     u32    // resolved TypeDesc index (filled by sema)
    a:           u32    // primary child / sym_id / head of list
    b:           u32    // secondary child / ret type / else branch / step
    c:           u32    // third child / body / ret2 type / hi bound
    d:           u32    // fourth child / extra / sym_id
    next:        u32    // next sibling in linked list (0 = end)
    ptr:         u64    // identifier / string / raw payload pointer
    len:         u64    // identifier / string / raw payload byte length
    val:         u64    // integer constant / auxiliary value
end
assert AstNode.SIZE == 64

// ---- AST Node Flags ----
NFLG_EXPORT_C   = 1     // export "c" function
NFLG_EXTERN_C   = 2     // extern "c" function
NFLG_EXTERN_ASM = 4     // extern "asm" function
NFLG_CONST_PTR  = 8     // *const T type node
NFLG_HAS_CALLS  = 16    // function contains at least one call
NFLG_ADDR_TAKEN = 32    // local variable had its address taken (&x)
NFLG_HAS_RET2     = 64    // function returns 2 values (T1, T2)
NFLG_HAS_INIT     = 128   // local declaration has an initializer
NFLG_ZERO_REST    = 256   // record literal ends with ..0
NFLG_METHOD       = 512   // method declaration: function Type.method(...)
NFLG_TOP_CONST_IF = 1024  // top-level const if (b/c are decl lists)
NFLG_USES_FP      = 2048  // module uses CPU FP ops (emit abi.farg0, abi.farg1 in clobbers)
NFLG_EXPORT       = 4096  // module-level Hydro export visibility (function/struct/enum/const)
NFLG_PACKED       = 8192  // struct Name, packed (byte-packed layout, align=1)
NFLG_ASM_FP         = 16384 // asm portable clobbers abi.volatile / vector regs
NFLG_ASM_WIDE       = 32768 // asm portable clobbers abi.volatile_gp
NFLG_HAS_WIDE_CALL  = 65536 // function contains a call with >= 5 args (win64_x64 needs outargs 48)
NFLG_UNION          = 131072 // union Name ... end (NK_STRUCT_DECL with all fields at offset 0)
NFLG_INDIRECT_CALL  = 262144 // NK_CALL through a TY_FN function pointer (invoke_ind)
NFLG_HAS_DEFER      = 524288 // function contains at least one defer statement
NFLG_NO_INLINE      = 1048576 // call site gated from auto-inlining by caller pressure/budget/site cap
NFLG_INLINE         = 2097152 // explicit `inline function` modifier
NFLG_NOINLINE       = 4194304 // explicit `noinline function` modifier (never inlined)
NFLG_STATIC_ARRAY   = 1073741824 // identifier or qualified name with read-only static storage
NFLG_PAREN          = 8388608 // expression root was explicitly parenthesized
NFLG_DISTINCT       = 16777216 // `type Name = distinct T` nominal type
NFLG_BOUND_PROVEN   = 33554432 // span index proven in-bounds by sema
NFLG_KEEP_PREFIX    = 67108864 // exported function keeps a legacy module prefix
NFLG_EMBED          = 536870912 // bodyless accessor; val = path literal node, literal.val = alignment
NFLG_NATIVE_SEVEN   = 268435456 // native seven-word call, or function containing one
NFLG_KEEP_C_NAME    = 134217728 // exported function keeps a legacy C spelling
NFLG_REG_LOCAL      = 2147483648 // explicit register-pinned local

// ---- Region Attribute Flags (stored in NK_REGION_DECL.op) ----
REG_ATTR_ALLOC      = 1
REG_ATTR_WRITE      = 2
REG_ATTR_EXEC       = 4
REG_ATTR_NOBITS     = 8
REG_ATTR_ALLOW_SIMD = 16
REG_ATTR_RELRO      = 32

// ---- AST Node Kinds ----
NK_NONE         = 0
NK_MODULE       = 1     // a = first top-level decl (linked via .next)
NK_CONST_DECL   = 2     // a = type, b = initializer, d = sym_id; arrays: b = expr list, op = width, c = byte size, val = packed bytes
NK_STRUCT_DECL  = 3     // ptr/len = name, a = first NK_FIELD_DECL, d = sym_id
NK_FIELD_DECL   = 4     // ptr/len = name, a = type_node, val = computed byte offset
NK_FUNC_DECL    = 5     // ptr/len = name, a = first NK_PARAM, b = ret1_type_node, c = body_block (or 0 for extern), d = sym_id, op = ret2_type_node
NK_PARAM        = 6     // ptr/len = name, a = type_node, d = sym_id, val = param index 0..5
NK_CONST_ASSERT = 7     // a = const bool expr
NK_RAW_ASM      = 8     // ptr/len = raw [=[...]=] payload
NK_IMPORT_DECL  = 9     // ptr/len = path, a = alias NK_IDENT node, d = module sym_id
NK_EMIT_DECL    = 10    // ptr/len = module, a = member, d = module sym_id; op = placement kind
PLACE_REGION    = 0
LINK_SYMBOL     = 1
LINK_C_ALIAS    = 2     // b = public name NK_IDENT
NK_REGION_DECL  = 11    // ptr/len = region name, a = first child decl (linked via .next)
NK_ENUM_DECL    = 12    // ptr/len = name, a = underlying_ty_node, b = first NK_ENUM_VARIANT, d = sym_id
NK_ENUM_VARIANT = 13    // ptr/len = name, a = opt init_expr (0=auto), val = computed value, d = sym_id
NK_SHADER_DECL  = 14    // ptr/len = name, a = first NK_SHADER_BIND, b = body NK_BLOCK, c = NK_SHADER_META, d = sym_id, val = num_locals
NK_SHADER_BIND  = 15    // ptr/len = name, op = SHB_*, flags = SHB_READONLY|WRITEONLY, a = elem ty_node, b = slot expr, val = slot, d = sym_id

// Type AST nodes
NK_TY_NAME      = 16    // ptr/len = type name ("u64", "bool", "Arena", ...)
NK_TY_PTR       = 17    // a = pointee type node, flags & NFLG_CONST_PTR
NK_TY_ARRAY     = 18    // a = elem type node, b = length const expr
NK_SHADER_META  = 19    // a = lx, b = ly, c = lz, d = max_vregs, op = shared_bytes, flags = SHM_*
NK_SHADER_EMIT  = 20    // ptr/len = opt label, a = shader NK_IDENT, b = target NK_IDENT, d = shader sym_id, op = 1 if gpu.target
NK_TYPE_ALIAS   = 21    // ptr/len = alias name, a = target type node, d = sym_id
NK_NAMESPACE    = 22    // ptr/len = ns name, a = first child decl (linked via .next), d = sym_id
NK_MOD_VERSION  = 23    // val = (1<<48) | (maj<<32) | (min<<16) | pat
NK_PIN_DECL     = 24    // ptr/len = name, a = type_node, b = opt spec node (0=default), d = sym_id
NK_TY_FN        = 25    // a = first param type_node (linked via .next), b = ret type_node (0=void), val = param count
NK_REGION_ALIGN = 26    // val = alignment bytes (`align N` inside region)
NK_TY_SPAN      = 27    // []T / []const T: a = elem type_node, flags & NFLG_CONST_PTR
NK_FN_CONTRACT  = 28    // op = FNC_*, a = expr node (requires/ensures/writes), val = integer budget (stack_max/spills)

FNC_STACK_MAX   = 1
FNC_SPILLS      = 2
FNC_CALLS_NONE  = 3
FNC_REQUIRES      = 4
FNC_ENSURES       = 5
FNC_WRITES        = 6
FNC_ALLOCS_NONE   = 7
FNC_SYSCALLS_NONE = 8
FNC_READS         = 9
FNC_DISJOINT      = 10
FNC_TRUSTED       = 11
FNC_INVARIANT     = 12
FNC_DECREASES     = 13
FNC_ASSUME        = 14
FNC_SECRET        = 15  // a = list of NK_IDENT parameters, val = incoming GP word on each identifier
FNC_SECRET_MEM    = 16

SH_STAGE_COMPUTE  = 0
SH_STAGE_VERTEX   = 1
SH_STAGE_FRAGMENT = 2

SHB_UNIFORM     = 1
SHB_BUFFER      = 2
SHB_TEXTURE     = 3
SHB_MRT         = 4
SHB_INPUT       = 5
SHB_OUTPUT      = 6

SHSEM_NONE        = 0
SHSEM_IN_POS      = 1
SHSEM_IN_COL      = 2
SHSEM_IN_UV       = 3
SHSEM_INSTANCE_ID = 4
SHSEM_PRIM_ID     = 5
SHSEM_VARYINGS    = 6
SHSEM_CLIP_POS    = 7
SHSEM_MRT0        = 8
SHSEM_MRT1        = 9
SHSEM_MRT2        = 10
SHSEM_MRT3        = 11
SHSEM_VERTEX_INDEX = 12
SHB_READONLY    = 1
SHB_WRITEONLY   = 2
SHM_HAS_MAX_VREGS = 1
SHM_HAS_SHARED    = 2

// Statement AST nodes
NK_BLOCK        = 32    // a = first stmt (linked via .next)
NK_LOCAL        = 33    // ptr/len = name, a = type_node (0=inferred), b = init_expr (0=uninit), d = sym_id
NK_ASSIGN       = 34    // op = TK_EQ or compound (TK_PLUS_EQ..), a = lhs expr, b = rhs expr
NK_IF           = 35    // a = cond expr, b = then NK_BLOCK, c = else NK_BLOCK or nested NK_IF (0=none)
NK_WHILE        = 36    // a = cond expr, b = body NK_BLOCK
NK_FOR_RANGE    = 37    // ptr/len = loop var name, a = lo expr, b = hi expr, c = body NK_BLOCK, d = loop var sym_id
NK_BREAK        = 38
NK_CONTINUE     = 39
NK_RETURN       = 40    // a = expr1 (0=void), b = expr2 (0=single)
NK_EXPR_STMT    = 41    // a = expr
NK_LOCAL2       = 42    // ptr/len = name1, a = ty1_node, b = init_expr (NK_CALL), c = NK_LOCAL node2, d = sym1_id (0 if '_')
NK_MATCH        = 43    // a = selector expr, b = first NK_WHEN_ARM, c = else NK_BLOCK (0=none)
NK_WHEN_ARM     = 44    // a = first label expr, b = body NK_BLOCK
NK_CONST_IF     = 45    // a = cond expr, b = then block/decls, c = else block/NK_CONST_IF/decls, val = taken (0/1/2)
NK_CONST_FOR    = 46    // ptr/len = var name, a = lo expr, b = hi expr, c = template body, d = unrolled NK_BLOCK list head
NK_ASM_PORTABLE = 47    // a = first in NK_ASM_BIND, b = first out NK_ASM_BIND, ptr/len = raw payload, flags = NFLG_ASM_*

// Expression AST nodes
NK_INT_LIT      = 48    // val = u64 value
NK_BOOL_LIT     = 49    // val = 0 or 1
NK_NIL_LIT      = 50
NK_STR_LIT      = 51    // ptr/len = string literal slice (without quotes)
NK_IDENT        = 52    // ptr/len = name, d = resolved sym_id (filled by sema)
NK_UNARY        = 53    // op = OP_NEG / OP_BITNOT / OP_NOT / OP_ADDR / OP_DEREF, a = operand
NK_BINARY       = 54    // op = OP_*, a = lhs, b = rhs
NK_CAST         = 55    // a = expr, b = target type_node
NK_FIELD        = 56    // a = base expr, ptr/len = field name, val = byte offset (filled by sema)
NK_INDEX        = 57    // a = base expr, b = index expr
NK_CALL         = 58    // a = callee expr (NK_IDENT), b = first arg expr (linked via .next), c = arg_count, d = callee sym_id; val = INTR_SELECT for branchless select
NK_SIZEOF       = 59    // a = type_node, val = computed size (filled by sema)
NK_ALIGNOF      = 60    // a = type_node, val = computed align (filled by sema)
NK_OFFSETOF     = 61    // a = struct type_node, ptr/len = field name, val = computed offset (filled by sema)
NK_ENUM_DOT     = 62    // ptr/len = variant name, d = variant sym_id, val = variant value
NK_METHOD_CALL  = 63    // a = recv expr, b = first arg expr, c = arg_count, ptr/len = method name, d = method sym_id
NK_RECORD_LIT   = 64    // a = first NK_RECORD_FIELD, flags & NFLG_ZERO_REST
NK_RECORD_FIELD = 65    // ptr/len = field name, a = val expr, d = field sym_id, val = byte offset
NK_FLOAT_LIT    = 66    // ptr/len = source slice, val = f64 IEEE-754 bits, a = f32 IEEE-754 bits
NK_ASM_BIND     = 67    // op = 1(in)/2(out), ptr/len = asm alias name, a = expr/ident node, val = ASM_ROLE_*
NK_DEFER        = 68    // a = deferred stmt or NK_BLOCK
NK_SUBSPAN      = 69    // base[lo ..< hi]: a = base expr, b = lo expr, c = hi expr
NK_SPAN_CTOR    = 70    // span(ptr, len): a = ptr expr, b = len expr
NK_ASM_TARGET   = 71    // op = ASM_TGT_*, a = first in bind, b = first out bind, ptr/len = raw payload, flags = NFLG_ASM_*, val = ASM_MEM_*
NK_IMAGE        = 72    // a = first NK_RECORD_FIELD (image configuration)

IMAGE_ENTRY        = 1
IMAGE_ALIGN        = 2
IMAGE_IMPORTS      = 3
IMAGE_IMPORT_START = 4
IMAGE_IMPORT_END   = 5
IMAGE_IAT_START    = 6
IMAGE_IAT_END      = 7

ASM_TGT_PORTABLE   = 0
ASM_TGT_X86_64     = 1
ASM_TGT_AARCH64    = 2
ASM_TGT_SYSV_X64   = 3
ASM_TGT_WIN64_X64  = 4
ASM_TGT_DARWIN_X64 = 5
ASM_TGT_AAPCS64    = 6
ASM_TGT_WIN64_A64  = 7
ASM_TGT_DARWIN_A64 = 8

ASM_MEM_NONE       = 0
ASM_MEM_READ       = 1
ASM_MEM_WRITE      = 2
ASM_MEM_RW         = 3
ASM_MEM_VOLATILE   = 4

// ---- Operator Constants (for NK_UNARY / NK_BINARY) ----
OP_NONE         = 0
OP_NEG          = 1     // unary -
OP_BITNOT       = 2     // unary ~
OP_NOT          = 3     // unary not
OP_ADDR         = 4     // unary &
OP_DEREF        = 5     // postfix .*
OP_ADD          = 10    // +
OP_SUB          = 11    // -
OP_MUL          = 12    // *
OP_BITAND       = 13    // &
OP_BITOR        = 14    // |
OP_BITXOR       = 15    // ^
OP_SHL          = 16    // <<
OP_SHR          = 17    // >>
OP_EQ           = 18    // ==
OP_NEQ          = 19    // ~=
OP_LT           = 20    // <
OP_LE           = 21    // <=
OP_GT           = 22    // >
OP_GE           = 23    // >=
OP_AND          = 24    // and
OP_OR           = 25    // or
OP_DIV          = 26    // /
OP_MOD          = 27    // %

// ---- Built-in Systems Intrinsics (stored in NK_CALL.op; 0 = normal call) ----
INTR_NONE                = 0
INTR_BSWAP16             = 1
INTR_BSWAP32             = 2
INTR_BSWAP64             = 3
INTR_CLZ32               = 4
INTR_CLZ64               = 5
INTR_CTZ32               = 6
INTR_CTZ64               = 7
INTR_POPCNT32            = 8
INTR_POPCNT64            = 9
INTR_MMIO_READ8          = 10
INTR_MMIO_READ16         = 11
INTR_MMIO_READ32         = 12
INTR_MMIO_READ64         = 13
INTR_MMIO_WRITE8         = 14
INTR_MMIO_WRITE16        = 15
INTR_MMIO_WRITE32        = 16
INTR_MMIO_WRITE64        = 17
INTR_FENCE_R             = 18
INTR_FENCE_W             = 19
INTR_FENCE_RW            = 20
INTR_FENCE_IO            = 21
INTR_ATOMIC_LOAD_ACQ_U32 = 22
INTR_ATOMIC_LOAD_ACQ_U64 = 23
INTR_ATOMIC_STORE_REL_U32 = 24
INTR_ATOMIC_STORE_REL_U64 = 25
INTR_ATOMIC_CAS_U32      = 26
INTR_ATOMIC_CAS_U64      = 27
INTR_ATOMIC_FETCH_ADD_U32 = 28
INTR_ATOMIC_FETCH_ADD_U64 = 29
INTR_VEC_CTOR            = 30
INTR_VEC_DOT             = 31
INTR_VEC_MIN             = 32
INTR_VEC_MAX             = 33
INTR_VEC_CLAMP           = 34
INTR_ROL32               = 35
INTR_ROL64               = 36
INTR_ROR32               = 37
INTR_ROR64               = 38
INTR_MUL_WIDE_U64        = 39
INTR_MUL_WIDE_I64        = 40
INTR_DIVMOD_U64          = 41
INTR_DIVMOD_I64          = 42
INTR_SHUFFLE             = 43
INTR_TBL                 = 44
INTR_MOVEMASK            = 45
INTR_CLEAR_LOWEST_BIT32  = 46
INTR_CLEAR_LOWEST_BIT64  = 47
INTR_CMPEQ               = 48
INTR_LOAD_U8X16          = 49
INTR_LOAD_U8X32          = 50
INTR_STORE_U8X16         = 51
INTR_STORE_U8X32         = 52
INTR_SELECT              = 53

// ---- asm portable register roles (stored in NK_ASM_BIND.val) ----
ASM_ROLE_ARG0            = 0
ASM_ROLE_ARG1            = 1
ASM_ROLE_ARG2            = 2
ASM_ROLE_ARG3            = 3
ASM_ROLE_ARG4            = 4
ASM_ROLE_ARG5            = 5
ASM_ROLE_RET0            = 6
ASM_ROLE_RET1            = 7
ASM_ROLE_T0              = 8
ASM_ROLE_T1              = 9

// ---- Type Descriptor (32 bytes, power-of-two: idx << 5) ----
struct TypeDesc, layout=c
    kind:        u32    // TY_*
    size:        u32    // sizeof(T) in bytes
    align:       u32    // alignof(T) in bytes
    elem:        u32    // pointee / array elem type_id, or first field sym_id for struct
    count:       u32    // array length or struct field count
    sym_id:      u32    // owning struct sym_id (for TY_STRUCT)
    name_ptr:    u64    // struct name ptr (or 0)
end
assert TypeDesc.SIZE == 32

TY_VOID         = 0
TY_BOOL         = 1
TY_UINT         = 2     // u8, u16, u32, u64, usize (width = size)
TY_INT          = 3     // i8, i16, i32, i64, isize (width = size)
TY_FLOAT        = 4     // f32, f64
TY_PTR          = 5     // *T
TY_CONST_PTR    = 6     // *const T
TY_ARRAY        = 7     // [N]T
TY_STRUCT       = 8     // struct S
TY_UNTYPED_INT  = 9     // untyped integer literal
TY_NIL          = 10    // untyped nil pointer
TY_ENUM         = 11    // enum E: IntType (count = underlying int type_id, elem = first SYMK_ENUM_VAR)
TY_UNTYPED_FLOAT = 12   // untyped float literal
TY_VEC          = 13    // fixed 32-bit lane SIMD vector (f32x2..4, i32x2..4, u32x2..4)
TY_FN           = 14    // name_ptr: parameter type IDs followed by second return type
FN_PARAMS = 7
FN_RET2 = FN_PARAMS * 4
TY_ERROR        = 15    // poison/error type sentinel (suppresses cascading diagnostics)
TY_SPAN         = 16    // []T borrowed span (size=16, align=8, elem=elem_tid)
TY_CONST_SPAN   = 17    // []const T borrowed span (size=16, align=8, elem=elem_tid)
TY_DISTINCT     = 18    // type Name = distinct T (size=under.size, align=under.align, elem=under_tid, sym_id=owner)

// Pre-populated primitive TypeDesc IDs (initialized by sema.init_types)
TY_ID_VOID        = 0
TY_ID_BOOL        = 1
TY_ID_U8          = 2
TY_ID_U16         = 3
TY_ID_U32         = 4
TY_ID_U64         = 5
TY_ID_I8          = 6
TY_ID_I16         = 7
TY_ID_I32         = 8
TY_ID_I64         = 9
TY_ID_USIZE       = 10
TY_ID_ISIZE       = 11
TY_ID_F32         = 12
TY_ID_F64         = 13
TY_ID_UNTYPED_INT = 14
TY_ID_NIL         = 15
TY_ID_UNTYPED_FLOAT = 16
TY_ID_F32X2       = 17
TY_ID_F32X3       = 18
TY_ID_F32X4       = 19
TY_ID_I32X2       = 20
TY_ID_I32X3       = 21
TY_ID_I32X4       = 22
TY_ID_U32X2       = 23
TY_ID_U32X3       = 24
TY_ID_U32X4       = 25
TY_ID_U8X16       = 26
TY_ID_U8X32       = 27
TY_ID_I16X8       = 28
TY_ID_U16X8       = 29
TY_ID_I64X2       = 30
TY_ID_F64X2       = 31
TY_ID_ERROR       = 32
TY_FIRST_USER     = 33

// ---- Symbol Record (64 bytes, power-of-two: idx << 6; sym ID 0 = none) ----
struct Sym, layout=c
    kind:         u32   // SYMK_*
    type_id:      u32   // primary TypeDesc ID (for func: return 1 type)
    ret2_type_id: u32   // for func: return 2 type (0 = single/void)
    scope:        u32   // lexical scope depth (0 = module global)
    flags:        u32   // SFLG_*
    slot:         u32   // param idx (0..5), frame local slot idx, or struct field offset
    node_id:      u32   // defining AstNode ID
    next_field:   u32   // for SYMK_FIELD: next field Sym ID; for active non-field syms: hash bucket chain link (0 = end)
    name_ptr:     u64   // identifier slice pointer
    name_len:     u64   // identifier byte length
    val:          u64   // const value (for SYMK_CONST) or param count (for SYMK_FUNC)
    aux:          u64   // local slot count (for SYMK_FUNC) or field type size
end
assert Sym.SIZE == 64

SYMK_NONE       = 0
SYMK_CONST      = 1
SYMK_STRUCT     = 2
SYMK_FIELD      = 3
SYMK_FUNC       = 4
SYMK_PARAM      = 5
SYMK_LOCAL      = 6
SYMK_MODULE      = 7    // imported .asm module alias (val = head of SYMK_IMPORT_FUNC list)
SYMK_IMPORT_FUNC = 8    // imported .asm function (slot = mod sym_id, node_id = synthetic NK_FUNC_DECL)
SYMK_ENUM        = 9    // enum declaration (type_id = enum tid, val = head of SYMK_METHOD list)
SYMK_ENUM_VAR    = 10   // enum variant (type_id = enum tid, val = int value, next_field = next variant)
SYMK_METHOD      = 11   // method on struct/enum (slot = owner type sym_id, next_field = next method)
SYMK_SHADER      = 12   // GPU shader declaration (node_id = NK_SHADER_DECL)
SYMK_SH_UNIFORM  = 13   // shader uniform binding (type_id = u32|i32|f32, slot = 0..63)
SYMK_SH_BUFFER   = 14   // shader buffer binding (type_id = elem u32|i32|f32, slot = 0..3, flags = SHB_READONLY|WRITEONLY)
SYMK_TYPE_ALIAS  = 15   // transparent type alias (type_id = resolved target tid, node_id = NK_TYPE_ALIAS)
SYMK_NAMESPACE   = 16   // lexical intra-file namespace (val = head of member list, node_id = NK_NAMESPACE)
SYMK_PIN         = 17   // pinned global register (type_id = scalar/ptr tid, node_id = NK_PIN_DECL, aux = next pin sym_id)
SYMK_SH_TEXTURE  = 18   // shader texture binding (slot = 0..3)
SYMK_SH_INPUT    = 19   // shader stage input binding (flags = SHSEM_*, slot = vreg base)
SYMK_SH_OUTPUT   = 20   // shader stage output binding (flags = SHSEM_*, slot = vreg base)
SYMK_SH_EMIT     = 21   // labeled shader emit artifact (`lbl: emit sh as target`; &lbl -> *const u8, lbl.SIZE -> int)

SFLG_EXPORT_C   = 1
SFLG_EXTERN_C   = 2
SFLG_EXTERN_ASM = 4
SFLG_INIT       = 8     // definite-initialization bit for locals
SFLG_READONLY   = 16    // read-only loop induction variable (for i in lo ..< hi)
SFLG_ADDR_TAKEN    = 32    // local had &x taken
SFLG_HAS_CALLS     = 64    // function makes calls
SFLG_WIDE_CLOBBERS = 128   // function may clobber beyond tight portable GP set (needs abi.volatile_gp)
SFLG_EXPORT        = 256   // module-level exported symbol (function/method/struct/enum/const)
SFLG_FP_CLOBBERS   = 512   // function directly or transitively clobbers FP/vector regs (needs abi.volatile)
SFLG_UNION         = 1024  // SYMK_STRUCT is a union (all fields at offset 0)
SFLG_PIN_READ      = 2048  // function directly or transitively reads a pinned register
SFLG_PIN_WRITE     = 4096  // function directly or transitively writes a pinned register
SFLG_EVALUATING    = 8192  // cycle guard while evaluating const / laying out struct / resolving alias
SFLG_LAID_OUT      = 16384 // struct/union layout finalized (for on-demand layout)
SFLG_PACKED        = 32768 // packed struct layout (align=1, no field/tail padding)
SFLG_EMITTED       = 65536 // struct/union already emitted in topological codegen order
SFLG_ROOT_MOD      = 131072 // SYMK_MODULE directly imported at root compilation unit (import_depth == 0)
SFLG_INLINE        = 262144 // explicit `inline function` modifier (generous inlining budget)
SFLG_NOINLINE      = 524288 // explicit `noinline function` modifier (never inlined)
SFLG_CLOBBER_PROVEN = 1048576 // imported .asm func/method clobbers proven by local contract or resolved alias target
SFLG_STATIC_ARRAY   = 4194304 // SYMK_CONST with storage instead of an immediate value
SFLG_DISTINCT       = 2097152 // SYMK_TYPE_ALIAS is a nominal `distinct` type
SFLG_REG_LOCAL      = 8388608 // explicit register-pinned local

// ---- Cross-Module Function Interfaces ----
// All functions preserve callee-saved regs + `state` (and `x8` on aarch64) and have `stack_net 0`.
//
// sys.asm:
//   sys.exit(code: abi.arg0)                                           [noreturn]
//   sys.alloc(bytes: abi.arg0) -> ptr: abi.ret0
//   sys.write_fd(fd: abi.arg0, buf: abi.arg1, len: abi.arg2)
//   sys.write_cstr(fd: abi.arg0, cstr: abi.arg1)
//   sys.read_file(path: abi.arg0) -> (ptr: abi.ret0, len: abi.ret1)    [ptr=0 on err]
//   sys.write_file(path: abi.arg0, buf: abi.arg1, len: abi.arg2) -> ok: abi.ret0
//   sys.file_exists(path: abi.arg0) -> ok: abi.ret0
//   sys.readlink_exe(buf: abi.arg0, cap: abi.arg1) -> len: abi.ret0    [0 on err]
//   sys.strlen(cstr: abi.arg0) -> len: abi.ret0
//   sys.streq_slice(p1: abi.arg0, l1: abi.arg1, p2: abi.arg2, l2: abi.arg3) -> eq: abi.ret0
//   sys.streq_cstr(p1: abi.arg0, l1: abi.arg1, cstr: abi.arg2) -> eq: abi.ret0
//   sys.diag_err(line: abi.arg0, msg_cstr: abi.arg1)
//   sys.out_bytes(buf: abi.arg0, len: abi.arg1)
//   sys.out_cstr(cstr: abi.arg0)
//   sys.out_ch(ch: abi.arg0)
//   sys.out_u64(val: abi.arg0)
//   sys.out_i64(val: abi.arg0)
//   sys.out_nl()
//
// lexer.asm:
//   lexer.tokenize() -> ok: abi.ret0                                    [1=ok, 0=err]
//   lexer.dump_tokens()
//
// parser.asm:
//   parser.module() -> root_node: abi.ret0                       [0=err]
//   parser.dump_ast(node_id: abi.arg0, indent: abi.arg1)
//
// sema.asm:
//   sema.check(root_node: abi.arg0) -> ok: abi.ret0             [1=ok, 0=err]
//
// interop.asm:
//   interop.load_import(import_node_id: abi.arg0, mod_sym_id: abi.arg1)
//   interop.lookup_mod_member(mod_sym_id: abi.arg0, name_ptr: abi.arg1, name_len: abi.arg2) -> sym_id: abi.ret0
//
// emit.asm (included as `codegen`):
//   codegen.module(root_node: abi.arg0) -> ok: abi.ret0           [1=ok, 0=err]
//
// main.asm:
//   main.host_main(argc: abi.arg0, argv: abi.arg1) -> exit_code: abi.ret0
