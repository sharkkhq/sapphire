// Sapphire Assembly-Time Dead-Routine Elimination (`--gc`)
// Sound reachability pruning over imported library regions (zero runtime cost).
// Runs after parsing and before layout/relaxation/emission for both raw and elf64-obj.

// GcCtx layout (64 bytes, kept in x27 throughout run_gc)
GC_CHUNKS     = 0       // Chunk* array
GC_N_CHUNKS   = 8       // u64 count
GC_CAP_CHUNKS = 16      // u64 capacity
GC_SYM_CHUNK  = 24      // i32[ST_SYM_LEN] sym_idx -> chunk_idx (-1 if none)
GC_CONST_VIS  = 32      // u8[ST_SYM_LEN] visited flags for SYM_CONST
GC_WL         = 40      // u32[cap_chunks] BFS worklist
GC_WL_HEAD    = 48      // u64
GC_WL_TAIL    = 56      // u64
GC_SIZE       = 64

// Chunk layout (64 bytes = 1 << 6)
CK_STMTS   = 0          // Stmt* base pointer
CK_START   = 8          // u64 start index (inclusive)
CK_END     = 16         // u64 end index (exclusive)
CK_MOD     = 24         // u64 owning module id (0 = root, >0 = imported)
CK_SRC_REG = 32         // i64 source region id
CK_FLAGS   = 40         // bit0=alive, bit1=is_root, bit2=fallthrough_next
CK_REG_IDX = 48         // i64 (-1 for raw ST_STMTS, >=0 for elf64-obj RegRec)
CK_HAS_LBL = 56         // u64 (1 if chunk defines a top-level SYM_LABEL)
CK_SIZE    = 64

CKF_ALIVE     = 1
CKF_ROOT      = 2
CKF_FALLTHRU  = 4

align 4
// run_gc() — partition emitted streams, trace reachability from roots, compact dead chunks
run_gc:
    stp x29, x30, [sp, -96]!
    stp x19, x20, [sp, 16]
    stp x21, x22, [sp, 32]
    stp x23, x24, [sp, 48]
    stp x25, x26, [sp, 64]
    str x27, [sp, 80]

    str xzr, [x28, sapphire.ST_GC_KEPT]
    str xzr, [x28, sapphire.ST_GC_PRUNED]
    str xzr, [x28, sapphire.ST_GC_STMTS_RM]

    // Count total emitted statements across raw or elf64-obj streams
    ldr x19, [x28, sapphire.ST_OUT_FMT]
    cmp x19, sapphire.FMT_ELF64_OBJ
    b.eq .cnt_obj
    ldr x20, [x28, sapphire.ST_STMT_LEN]
    b .cnt_done
.cnt_obj:
    mov x20, 0
    mov x21, 0
    ldr x22, [x28, sapphire.ST_REG_LEN]
.cnt_olp:
    cmp x21, x22
    b.ge .cnt_done
    mov x0, x21
    bl core.reg_ptr
    ldr x1, [x0, sapphire.RG_EMITTED]
    cbz x1, .cnt_onx
    ldr x1, [x0, sapphire.RG_STMT_LEN]
    add x20, x20, x1
.cnt_onx:
    add x21, x21, 1
    b .cnt_olp

.cnt_done:
    cbz x20, .ret
    add x20, x20, 64                    // chunk capacity = total_stmts + 64

    // Allocate GcCtx
    mov x0, GC_SIZE
    bl sys.alloc
    mov x27, x0
    str x20, [x27, GC_CAP_CHUNKS]

    // Allocate chunks[cap], wl[cap]
    lsl x0, x20, 6                      // cap * 64
    bl sys.alloc
    str x0, [x27, GC_CHUNKS]
    lsl x0, x20, 2                      // cap * 4
    bl sys.alloc
    str x0, [x27, GC_WL]

    // Allocate sym_to_chunk[ST_SYM_LEN] filled with -1, and const_vis[ST_SYM_LEN]
    ldr x21, [x28, sapphire.ST_SYM_LEN]
    add x21, x21, 1
    lsl x0, x21, 2
    bl sys.alloc
    str x0, [x27, GC_SYM_CHUNK]
    mov x1, 0
    mov w2, -1
.init_sc:
    cmp x1, x21
    b.ge .init_sc_done
    str w2, [x0, x1, lsl 2]
    add x1, x1, 1
    b .init_sc
.init_sc_done:
    mov x0, x21
    bl sys.alloc
    str x0, [x27, GC_CONST_VIS]

    // 1. Partition emitted statement streams into atomic chunks
    cmp x19, sapphire.FMT_ELF64_OBJ
    b.eq .part_obj
    ldr x0, [x28, sapphire.ST_STMTS]
    ldr x1, [x28, sapphire.ST_STMT_LEN]
    mov x2, -1
    bl partition_stream
    b .seed_roots

.part_obj:
    mov x21, 0
    ldr x22, [x28, sapphire.ST_REG_LEN]
.part_olp:
    cmp x21, x22
    b.ge .seed_roots
    mov x0, x21
    bl core.reg_ptr
    ldr x1, [x0, sapphire.RG_EMITTED]
    cbz x1, .part_onx
    ldr x1, [x0, sapphire.RG_STMT_LEN]
    cbz x1, .part_onx
    ldr x0, [x0, sapphire.RG_STMTS]
    mov x2, x21
    bl partition_stream
.part_onx:
    add x21, x21, 1
    b .part_olp

    // 2. Seed GC roots
.seed_roots:
    // 2a. Every root chunk (mod == 0 or unlabeled imported payload)
    mov x21, 0
    ldr x22, [x27, GC_N_CHUNKS]
    ldr x23, [x27, GC_CHUNKS]
.sr_chk:
    cmp x21, x22
    b.ge .sr_exports
    add x4, x23, x21, lsl 6
    ldr x5, [x4, CK_FLAGS]
    tst x5, CKF_ROOT
    b.eq .sr_chk_nx
    mov x0, x21
    bl mark_chunk
.sr_chk_nx:
    add x21, x21, 1
    b .sr_chk

    // 2b. All exported symbols
.sr_exports:
    mov x21, 0
    ldr x22, [x28, sapphire.ST_EXPORT_LEN]
.sr_exp_lp:
    cmp x21, x22
    b.ge .sr_addr_regs
    ldr x23, [x28, sapphire.ST_EXPORTS]
    mov x4, sapphire.ED_SIZE
    madd x23, x21, x4, x23
    ldr x0, [x23, sapphire.ED_MOD]
    ldr x1, [x23, sapphire.ED_NAME]
    bl core.find_ordinary_sym
    cmp x0, 0
    b.lt .sr_exp_nx
    bl mark_sym
.sr_exp_nx:
    add x21, x21, 1
    b .sr_exp_lp

    // 2c. All address= region base expressions
.sr_addr_regs:
    mov x21, 0
    ldr x22, [x28, sapphire.ST_REG_LEN]
.sr_ar_lp:
    cmp x21, x22
    b.ge .sr_asserts
    mov x0, x21
    bl core.reg_ptr
    mov x23, x0
    ldr x0, [x23, sapphire.RG_ADDR_EXPR]
    cbz x0, .sr_ar_nx
    ldr x1, [x23, sapphire.RG_ADDR_MOD]
    ldr x2, [x23, sapphire.RG_ADDR_SCOPE]
    mov x3, -1
    bl walk_expr
.sr_ar_nx:
    add x21, x21, 1
    b .sr_ar_lp

    // 2d. All root-module (mod == 0) asserts
.sr_asserts:
    ldr x0, [x28, sapphire.ST_ASSERTS]
    ldr x1, [x28, sapphire.ST_ASSERT_LEN]
    bl seed_root_asserts
    cmp x19, sapphire.FMT_ELF64_OBJ
    b.ne .bfs_loop
    mov x21, 0
    ldr x22, [x28, sapphire.ST_REG_LEN]
.sr_oa_lp:
    cmp x21, x22
    b.ge .bfs_loop
    mov x0, x21
    bl core.reg_ptr
    ldr x1, [x0, sapphire.RG_EMITTED]
    cbz x1, .sr_oa_nx
    ldr x1, [x0, sapphire.RG_ASRT_LEN]
    ldr x0, [x0, sapphire.RG_ASSERTS]
    bl seed_root_asserts
.sr_oa_nx:
    add x21, x21, 1
    b .sr_oa_lp

    // 3. Worklist BFS
.bfs_loop:
    ldr x21, [x27, GC_WL_HEAD]
    ldr x22, [x27, GC_WL_TAIL]
    cmp x21, x22
    b.ge .count_stats
    ldr x4, [x27, GC_WL]
    ldr w23, [x4, x21, lsl 2]           // c = wl[head++]
    add x21, x21, 1
    str x21, [x27, GC_WL_HEAD]

    ldr x4, [x27, GC_CHUNKS]
    add x24, x4, x23, lsl 6             // Chunk*

    // Fall-through edge to c + 1
    ldr x5, [x24, CK_FLAGS]
    tst x5, CKF_FALLTHRU
    b.eq .bfs_stmts
    add x0, x23, 1
    bl mark_chunk

.bfs_stmts:
    ldr x25, [x24, CK_START]
    ldr x26, [x24, CK_END]
.bfs_slp:
    cmp x25, x26
    b.ge .bfs_chk_asserts
    ldr x4, [x24, CK_STMTS]
    mov x5, sapphire.SN_SIZE
    madd x0, x25, x5, x4                // Stmt*
    bl scan_stmt_refs
    add x25, x25, 1
    b .bfs_slp

.bfs_chk_asserts:
    // Walk any imported assert positioned inside or at the boundary of this live chunk
    ldr x4, [x24, CK_MOD]
    cbz x4, .bfs_loop                   // mod 0 asserts were already seeded
    mov x0, x24
    bl scan_chunk_asserts
    b .bfs_loop

    // 4. Tally kept / pruned imported routine chunks
.count_stats:
    mov x21, 0
    ldr x22, [x27, GC_N_CHUNKS]
    ldr x23, [x27, GC_CHUNKS]
    mov x24, 0                          // kept
    mov x25, 0                          // pruned
.cs_lp:
    cmp x21, x22
    b.ge .cs_store
    add x4, x23, x21, lsl 6
    ldr x5, [x4, CK_MOD]
    cbz x5, .cs_nx
    ldr x6, [x4, CK_FLAGS]
    tst x6, CKF_ROOT
    b.ne .cs_nx
    tst x6, CKF_ALIVE
    b.eq .cs_pruned
    add x24, x24, 1
    b .cs_nx
.cs_pruned:
    add x25, x25, 1
.cs_nx:
    add x21, x21, 1
    b .cs_lp
.cs_store:
    str x24, [x28, sapphire.ST_GC_KEPT]
    str x25, [x28, sapphire.ST_GC_PRUNED]

    // Fast exit if nothing was pruned
    cbz x25, .ret

    // 5. Compact dead statements out of stream(s) & remap anchor/match/assert indices
    cmp x19, sapphire.FMT_ELF64_OBJ
    b.eq .comp_obj
    mov x0, -1
    bl compact_stream
    b .ret

.comp_obj:
    mov x21, 0
    ldr x22, [x28, sapphire.ST_REG_LEN]
.comp_olp:
    cmp x21, x22
    b.ge .ret
    mov x0, x21
    bl core.reg_ptr
    ldr x1, [x0, sapphire.RG_EMITTED]
    cbz x1, .comp_onx
    ldr x1, [x0, sapphire.RG_STMT_LEN]
    cbz x1, .comp_onx
    mov x0, x21
    bl compact_stream
.comp_onx:
    add x21, x21, 1
    b .comp_olp

.ret:
    ldr x27, [sp, 80]
    ldp x25, x26, [sp, 64]
    ldp x23, x24, [sp, 48]
    ldp x21, x22, [sp, 32]
    ldp x19, x20, [sp, 16]
    ldp x29, x30, [sp], 96
    ret

// ============================================================================
// Chunk Partitioning & Fall-Through Detection
// ============================================================================

// open_chunk(x0=stmts, x1=start, x2=mod, x3=src_reg, x4=flags, x5=reg_idx, x6=has_lbl) -> x0=chunk_idx
open_chunk:
    ldr x7, [x27, GC_N_CHUNKS]
    ldr x8, [x27, GC_CHUNKS]
    add x9, x8, x7, lsl 6
    str x0, [x9, CK_STMTS]
    str x1, [x9, CK_START]
    str x1, [x9, CK_END]
    str x2, [x9, CK_MOD]
    str x3, [x9, CK_SRC_REG]
    str x4, [x9, CK_FLAGS]
    str x5, [x9, CK_REG_IDX]
    str x6, [x9, CK_HAS_LBL]
    add x10, x7, 1
    str x10, [x27, GC_N_CHUNKS]
    mov x0, x7
    ret

// close_chunk(x0=chunk_idx, x1=end_idx)
close_chunk:
    cmp x0, 0
    b.lt .cc_ret
    ldr x2, [x27, GC_CHUNKS]
    add x2, x2, x0, lsl 6
    str x1, [x2, CK_END]
.cc_ret:
    ret

// partition_stream(x0=stmts, x1=stmt_len, x2=reg_idx)
partition_stream:
    stp x29, x30, [sp, -112]!
    stp x19, x20, [sp, 16]
    stp x21, x22, [sp, 32]
    stp x23, x24, [sp, 48]
    stp x25, x26, [sp, 64]
    // [sp, 80] = cur_src_reg, [sp, 88] = pending_align, [sp, 96] = first_chunk, [sp, 104] = reg_idx

    mov x19, x0                         // stmts
    mov x20, x1                         // stmt_len
    str x2, [sp, 104]                   // reg_idx
    ldr x4, [x27, GC_N_CHUNKS]
    str x4, [sp, 96]                    // first_chunk
    mov x21, 0                          // i = 0
    mov x22, -1                         // cur_chunk
    mov x23, -1                         // cur_mod
    mov x4, -2
    str x4, [sp, 80]                    // cur_src_reg
    mov x4, -1
    str x4, [sp, 88]                    // pending_align

.ps_lp:
    cmp x21, x20
    b.ge .ps_end
    mov x4, sapphire.SN_SIZE
    madd x24, x21, x4, x19              // Stmt*
    ldr x25, [x24, sapphire.SN_MOD]       // s_mod
    ldr x26, [x24, sapphire.SN_SRC_REG]   // s_reg
    ldr x10, [x24, sapphire.SN_KIND]      // s_kind

    // Root-module statement (mod == 0): always root chunk
    cbnz x25, .ps_imp
    mov x4, -1
    str x4, [sp, 88]
    cmp x22, 0
    b.lt .ps_open_root
    cbz x23, .ps_rec_sym
.ps_open_root:
    mov x0, x22
    mov x1, x21
    bl close_chunk
    mov x0, x19
    mov x1, x21
    mov x2, 0
    mov x3, x26
    mov x4, CKF_ROOT
    ldr x5, [sp, 104]
    mov x6, 0
    bl open_chunk
    mov x22, x0
    mov x23, 0
    str x26, [sp, 80]
    b .ps_rec_sym

.ps_imp:
    // Case 1: STMT_ALIGN in imported module -> may belong to an immediately following top-level label
    cmp x10, sapphire.STMT_ALIGN
    b.ne .ps_imp_not_aln
    cmp x22, 0
    b.lt .ps_aln_new
    cmp x25, x23
    b.ne .ps_aln_new
    ldr x4, [sp, 88]
    cmp x4, 0
    b.ge .ps_nx
    str x21, [sp, 88]
    b .ps_nx
.ps_aln_new:
    mov x0, x22
    mov x1, x21
    bl close_chunk
    mov x0, x19
    mov x1, x21
    mov x2, x25
    mov x3, x26
    mov x4, 0
    ldr x5, [sp, 104]
    mov x6, 0
    bl open_chunk
    mov x22, x0
    mov x23, x25
    str x26, [sp, 80]
    str x21, [sp, 88]
    b .ps_nx

.ps_imp_not_aln:
    // Case 2: Top-level SYM_LABEL in imported module -> starts a GC-eligible routine chunk
    cbnz x10, .ps_imp_other             // STMT_LABEL == 0
    ldr x0, [x24, sapphire.SN_ARG1]
    cmp x0, 0
    b.lt .ps_imp_other
    bl core.sym_ptr
    ldr x4, [x0, sapphire.SM_KIND]
    cbnz x4, .ps_imp_other              // SYM_LABEL == 0 (local/private stay in current chunk!)

    // Top-level label found! Check pending_align absorption
    ldr x11, [sp, 88]                   // pending_align
    mov x4, -1
    str x4, [sp, 88]
    cmp x22, 0
    b.lt .ps_lbl_fresh
    cmp x25, x23
    b.ne .ps_lbl_fresh
    cmp x11, 0
    b.lt .ps_lbl_fresh

    // Check if current chunk contains ONLY the leading pending STMT_ALIGNs
    ldr x4, [x27, GC_CHUNKS]
    add x5, x4, x22, lsl 6
    ldr x6, [x5, CK_HAS_LBL]
    cbnz x6, .ps_lbl_split_aln
    ldr x6, [x5, CK_START]
    cmp x6, x11
    b.ne .ps_lbl_split_aln
    // Reuse current align-only chunk as this label's chunk!
    mov x6, 1
    str x6, [x5, CK_HAS_LBL]
    str x26, [x5, CK_SRC_REG]
    str x26, [sp, 80]
    b .ps_rec_sym

.ps_lbl_split_aln:
    // Move pending trailing aligns from previous chunk to this new label's chunk
    mov x0, x22
    mov x1, x11
    bl close_chunk
    mov x0, x19
    mov x1, x11
    mov x2, x25
    mov x3, x26
    mov x4, 0
    ldr x5, [sp, 104]
    mov x6, 1
    bl open_chunk
    mov x22, x0
    mov x23, x25
    str x26, [sp, 80]
    b .ps_rec_sym

.ps_lbl_fresh:
    mov x0, x22
    mov x1, x21
    bl close_chunk
    mov x0, x19
    mov x1, x21
    mov x2, x25
    mov x3, x26
    mov x4, 0
    ldr x5, [sp, 104]
    mov x6, 1
    bl open_chunk
    mov x22, x0
    mov x23, x25
    str x26, [sp, 80]
    b .ps_rec_sym

.ps_imp_other:
    // Case 3: Body statement (insn/data/local label/anchor/etc.) in imported module
    mov x4, -1
    str x4, [sp, 88]
    cmp x22, 0
    b.lt .ps_imp_unlbl
    cmp x25, x23
    b.ne .ps_imp_unlbl
    ldr x4, [sp, 80]                    // cur_src_reg
    cmp x4, 0
    b.lt .ps_imp_upd_reg
    cmp x26, 0
    b.lt .ps_imp_chk_haslbl
    cmp x4, x26
    b.ne .ps_imp_unlbl
    b .ps_imp_chk_haslbl
.ps_imp_upd_reg:
    str x26, [sp, 80]
    ldr x4, [x27, GC_CHUNKS]
    add x5, x4, x22, lsl 6
    str x26, [x5, CK_SRC_REG]
.ps_imp_chk_haslbl:
    ldr x4, [x27, GC_CHUNKS]
    add x5, x4, x22, lsl 6
    ldr x6, [x5, CK_HAS_LBL]
    cbnz x6, .ps_rec_sym
    // Unlabeled imported payload (after leading align) -> conservatively mark root!
    ldr x6, [x5, CK_FLAGS]
    orr x6, x6, CKF_ROOT
    str x6, [x5, CK_FLAGS]
    b .ps_rec_sym

.ps_imp_unlbl:
    mov x0, x22
    mov x1, x21
    bl close_chunk
    mov x0, x19
    mov x1, x21
    mov x2, x25
    mov x3, x26
    mov x4, CKF_ROOT
    ldr x5, [sp, 104]
    mov x6, 0
    bl open_chunk
    mov x22, x0
    mov x23, x25
    str x26, [sp, 80]

.ps_rec_sym:
    // Map STMT_LABEL and STMT_ANCHOR symbols -> cur_chunk
    ldr x10, [x24, sapphire.SN_KIND]
    cbz x10, .ps_rs_do                  // STMT_LABEL == 0
    cmp x10, sapphire.STMT_ANCHOR
    b.ne .ps_nx
.ps_rs_do:
    ldr x11, [x24, sapphire.SN_ARG1]
    cmp x11, 0
    b.lt .ps_nx
    ldr x4, [x27, GC_SYM_CHUNK]
    str w22, [x4, x11, lsl 2]

.ps_nx:
    add x21, x21, 1
    b .ps_lp

.ps_end:
    mov x0, x22
    mov x1, x20
    bl close_chunk

    // Post-pass over stream chunks: mark stray align-only chunks as root & compute fall-through edges
    ldr x21, [sp, 96]                   // c = first_chunk
    ldr x22, [x27, GC_N_CHUNKS]
    ldr x23, [x27, GC_CHUNKS]
.ps_post:
    cmp x21, x22
    b.ge .ps_ret
    add x24, x23, x21, lsl 6            // Chunk* c
    ldr x4, [x24, CK_HAS_LBL]
    cbnz x4, .ps_chk_ft
    ldr x5, [x24, CK_FLAGS]
    orr x5, x5, CKF_ROOT
    str x5, [x24, CK_FLAGS]
.ps_chk_ft:
    add x6, x21, 1
    cmp x6, x22
    b.ge .ps_post_nx
    ldr x4, [x24, CK_MOD]
    cbz x4, .ps_post_nx                 // root does not fall into imported emit
    add x25, x23, x6, lsl 6             // Chunk* c+1
    ldr x5, [x25, CK_MOD]
    cmp x4, x5
    b.ne .ps_post_nx
    ldr x4, [x24, CK_SRC_REG]
    ldr x5, [x25, CK_SRC_REG]
    cmp x4, x5
    b.ne .ps_post_nx
    mov x0, x24
    bl chunk_falls_through
    cbz x0, .ps_post_nx
    ldr x5, [x24, CK_FLAGS]
    orr x5, x5, CKF_FALLTHRU
    str x5, [x24, CK_FLAGS]
.ps_post_nx:
    add x21, x21, 1
    b .ps_post

.ps_ret:
    ldp x25, x26, [sp, 64]
    ldp x23, x24, [sp, 48]
    ldp x21, x22, [sp, 32]
    ldp x19, x20, [sp, 16]
    ldp x29, x30, [sp], 112
    ret

// chunk_falls_through(x0=Chunk*) -> x0=1 if chunk can fall through to next chunk, else 0
chunk_falls_through:
    stp x29, x30, [sp, -48]!
    stp x19, x20, [sp, 16]
    stp x21, x22, [sp, 32]
    ldr x19, [x0, CK_STMTS]
    ldr x20, [x0, CK_START]
    ldr x21, [x0, CK_END]
.cft_lp:
    cmp x21, x20
    b.le .cft_yes                       // label-only chunk (e.g., foo:\nbar:) falls through!
    sub x21, x21, 1
    mov x4, sapphire.SN_SIZE
    madd x22, x21, x4, x19
    ldr x5, [x22, sapphire.SN_KIND]
    cmp x5, sapphire.STMT_ANCHOR
    b.eq .cft_lp
    cmp x5, sapphire.STMT_ALIGN
    b.eq .cft_lp
    cmp x5, sapphire.STMT_LABEL
    b.eq .cft_yes                       // trailing label with no following insn -> fallthrough
    cmp x5, sapphire.STMT_INSN
    b.ne .cft_no                        // DATA / FILL / PADTO / RESERVE do not execute/fall through

    // Check if mnemonic is an unconditional terminator
    ldr x6, [x22, sapphire.SN_ARG1]
    ldr x0, [x6]                        // XI_MNEM == 0 and AI_MNEM == 0!
    bl is_uncond_terminator
    cmp x0, 0
    cset x0, eq                         // 1 if NOT terminator, 0 if terminator
    b .cft_ret
.cft_yes:
    mov x0, 1
    b .cft_ret
.cft_no:
    mov x0, 0
.cft_ret:
    ldp x21, x22, [sp, 32]
    ldp x19, x20, [sp, 16]
    ldp x29, x30, [sp], 48
    ret

// is_uncond_terminator(x0=mnem_cstr) -> x0=1 if unconditional control terminator, else 0
is_uncond_terminator:
    stp x29, x30, [sp, -32]!
    stp x19, x20, [sp, 16]
    mov x19, x0
    ldr x4, [x28, sapphire.ST_ARCH]
    cmp x4, sapphire.ARCH_AARCH64
    b.eq .iut_a64
    adr x20, .x86_terms
    b .iut_lp
.iut_a64:
    adr x20, .a64_terms
.iut_lp:
    ldr x1, [x20], 8
    cbz x1, .iut_no
    mov x0, x19
    bl sys.strcaseeq
    cbnz x0, .iut_yes
    b .iut_lp
.iut_yes:
    mov x0, 1
    b .iut_ret
.iut_no:
    mov x0, 0
.iut_ret:
    ldp x19, x20, [sp, 16]
    ldp x29, x30, [sp], 32
    ret

align 8
.x86_terms:
    qword .t_ret, .t_retn, .t_retf, .t_iret, .t_iretq, .t_iretd, .t_jmp, .t_ud2, .t_hlt, 0
.a64_terms:
    qword .t_ret, .t_b, .t_br, .t_eret, .t_brk, .t_hlt, 0
.t_ret:   byte "ret", 0
.t_retn:  byte "retn", 0
.t_retf:  byte "retf", 0
.t_iret:  byte "iret", 0
.t_iretq: byte "iretq", 0
.t_iretd: byte "iretd", 0
.t_jmp:   byte "jmp", 0
.t_ud2:   byte "ud2", 0
.t_hlt:   byte "hlt", 0
.t_b:     byte "b", 0
.t_br:    byte "br", 0
.t_eret:  byte "eret", 0
.t_brk:   byte "brk", 0

// ============================================================================
// Reachability Marking & Expression Reference Traversal
// ============================================================================

align 4
// mark_chunk(x0=chunk_idx)
mark_chunk:
    cmp x0, 0
    b.lt .mc_ret
    ldr x1, [x27, GC_N_CHUNKS]
    cmp x0, x1
    b.ge .mc_ret
    ldr x2, [x27, GC_CHUNKS]
    add x3, x2, x0, lsl 6
    ldr x4, [x3, CK_FLAGS]
    tst x4, CKF_ALIVE
    b.ne .mc_ret
    orr x4, x4, CKF_ALIVE
    str x4, [x3, CK_FLAGS]
    ldr x5, [x27, GC_WL]
    ldr x6, [x27, GC_WL_TAIL]
    str w0, [x5, x6, lsl 2]
    add x6, x6, 1
    str x6, [x27, GC_WL_TAIL]
.mc_ret:
    ret

// mark_sym(x0=sym_idx) — follows SYM_ALIAS chains, walks SYM_CONST exprs, marks label chunks
mark_sym:
    stp x29, x30, [sp, -32]!
    stp x19, x20, [sp, 16]
    mov x19, x0
    mov x20, 0                          // alias hop guard
.ms_lp:
    cmp x19, 0
    b.lt .ms_ret
    ldr x1, [x28, sapphire.ST_SYM_LEN]
    cmp x19, x1
    b.ge .ms_ret
    mov x0, x19
    bl core.sym_ptr
    ldr x2, [x0, sapphire.SM_KIND]
    cmp x2, sapphire.SYM_ALIAS
    b.eq .ms_alias
    cmp x2, sapphire.SYM_CONST
    b.eq .ms_const
    cmp x2, sapphire.SYM_EXTERN
    b.eq .ms_ret
    // SYM_LABEL / SYM_LOCAL_LABEL / SYM_PRIVATE_LABEL
    ldr x3, [x27, GC_SYM_CHUNK]
    ldrsw x0, [x3, x19, lsl 2]
    cmp x0, 0
    b.lt .ms_ret
    bl mark_chunk
    b .ms_ret
.ms_alias:
    mov x0, x19
    bl core.resolve_alias_sym
    cmp x0, 0
    b.lt .ms_ret
    mov x19, x0
    add x20, x20, 1
    cmp x20, 64
    b.hi .ms_ret
    b .ms_lp
.ms_const:
    // Also mark anchor chunk if const captures `$`
    ldr x3, [x27, GC_SYM_CHUNK]
    ldrsw x4, [x3, x19, lsl 2]
    cmp x4, 0
    b.lt .ms_const_ev
    str x0, [sp, -16]!
    mov x0, x4
    bl mark_chunk
    ldr x0, [sp], 16
.ms_const_ev:
    ldr x3, [x27, GC_CONST_VIS]
    ldrb w4, [x3, x19]
    cbnz w4, .ms_ret
    mov w4, 1
    strb w4, [x3, x19]
    ldr x1, [x0, sapphire.SM_MOD]
    ldr x2, [x0, sapphire.SM_PARENT]
    ldr x3, [x0, sapphire.SM_REG_IDX]
    ldr x0, [x0, sapphire.SM_ADDR]        // Expr*
    bl walk_expr
.ms_ret:
    ldp x19, x20, [sp, 16]
    ldp x29, x30, [sp], 32
    ret

// walk_expr(x0=Expr*, x1=mod_id, x2=scope, x3=src_reg)
walk_expr:
    cbz x0, .we_quick_ret
    stp x29, x30, [sp, -64]!
    stp x19, x20, [sp, 16]
    stp x21, x22, [sp, 32]
    str x23, [sp, 48]

    mov x19, x0                         // Expr*
    mov x20, x1                         // mod_id
    mov x21, x2                         // scope
    mov x22, x3                         // src_reg
    ldr x4, [x19, sapphire.EX_KIND]

    cmp x4, sapphire.EXPR_INT
    b.eq .we_ret
    cmp x4, sapphire.EXPR_DOLLAR
    b.eq .we_ret
    cmp x4, sapphire.EXPR_UNARY
    b.eq .we_un
    cmp x4, sapphire.EXPR_RELOC
    b.eq .we_un
    cmp x4, sapphire.EXPR_BINARY
    b.eq .we_bin
    cmp x4, sapphire.EXPR_PRIV_SYM
    b.eq .we_priv
    cmp x4, sapphire.EXPR_LOCAL
    b.eq .we_loc
    cmp x4, sapphire.EXPR_QUAL
    b.eq .we_qual

    // EXPR_SYM: check region param binding first, then module ordinary symbol
    cmp x22, 0
    b.lt .we_sym_mod
    mov x0, x22
    bl core.reg_ptr
    mov x23, x0
    ldr x5, [x23, sapphire.RG_PARAM_LEN]
    cbz x5, .we_sym_mod
    ldr x6, [x23, sapphire.RG_PARAMS]
    mov x7, 0
.we_rp_lp:
    cmp x7, x5
    b.ge .we_sym_mod
    mov x8, sapphire.RP_SIZE
    madd x8, x7, x8, x6
    stp x5, x6, [sp, -32]!
    stp x7, x8, [sp, 16]
    ldr x0, [x8, sapphire.RP_NAME]
    ldr x1, [x19, sapphire.EX_B]
    bl sys.streq
    ldp x7, x8, [sp, 16]
    ldp x5, x6, [sp], 32
    cbnz x0, .we_rp_hit
    add x7, x7, 1
    b .we_rp_lp
.we_rp_hit:
    ldr x0, [x8, sapphire.RP_ARG]
    cbz x0, .we_rp_def
    ldr x1, [x8, sapphire.RP_ARG_MOD]
    ldr x2, [x8, sapphire.RP_ARG_SCOPE]
    ldr x3, [x8, sapphire.RP_ARG_REGION]
    bl walk_expr
    b .we_ret
.we_rp_def:
    ldr x0, [x8, sapphire.RP_DEFAULT]
    ldr x1, [x23, sapphire.RG_MOD]
    mov x2, -1
    mov x3, x22
    bl walk_expr
    b .we_ret

.we_sym_mod:
    mov x0, x20
    ldr x1, [x19, sapphire.EX_B]
    bl core.find_ordinary_sym
    cmp x0, 0
    b.lt .we_ret
    bl mark_sym
    b .we_ret

.we_un:
    ldr x0, [x19, sapphire.EX_A]
    mov x1, x20
    mov x2, x21
    mov x3, x22
    bl walk_expr
    b .we_ret

.we_bin:
    ldr x0, [x19, sapphire.EX_A]
    mov x1, x20
    mov x2, x21
    mov x3, x22
    bl walk_expr
    ldr x0, [x19, sapphire.EX_B]
    mov x1, x20
    mov x2, x21
    mov x3, x22
    bl walk_expr
    b .we_ret

.we_priv:
    ldr x0, [x19, sapphire.EX_LO]
    bl mark_sym
    b .we_ret

.we_loc:
    cmp x21, 0
    b.lt .we_ret
    mov x0, x21
    ldr x1, [x19, sapphire.EX_B]
    bl core.find_local_sym
    cmp x0, 0
    b.lt .we_ret
    bl mark_sym
    b .we_ret

.we_qual:
    mov x0, x20
    ldr x1, [x19, sapphire.EX_A]
    bl core.find_mod_in_scope
    cmp x0, 0
    b.lt .we_qual_loc
    ldr x1, [x19, sapphire.EX_B]
    bl core.find_ordinary_sym
    cmp x0, 0
    b.lt .we_ret
    bl mark_sym
    b .we_ret
.we_qual_loc:
    ldr x0, [x19, sapphire.EX_A]
    ldr x1, [x19, sapphire.EX_B]
    bl sys.str_join_dot
    mov x1, x0
    mov x0, x20
    bl core.find_ordinary_sym
    cmp x0, 0
    b.lt .we_ret
    bl mark_sym

.we_ret:
    ldr x23, [sp, 48]
    ldp x21, x22, [sp, 32]
    ldp x19, x20, [sp, 16]
    ldp x29, x30, [sp], 64
.we_quick_ret:
    ret

// scan_stmt_refs(x0=Stmt*) — walk all expressions referenced by an instruction or data directive
scan_stmt_refs:
    stp x29, x30, [sp, -64]!
    stp x19, x20, [sp, 16]
    stp x21, x22, [sp, 32]
    stp x23, x24, [sp, 48]

    mov x19, x0                         // Stmt*
    ldr x20, [x19, sapphire.SN_MOD]
    ldr x21, [x19, sapphire.SN_SCOPE]
    ldr x22, [x19, sapphire.SN_SRC_REG]
    ldr x4, [x19, sapphire.SN_KIND]

    cmp x4, sapphire.STMT_DATA
    b.eq .ssr_data
    cmp x4, sapphire.STMT_INSN
    b.ne .ssr_ret

    ldr x5, [x28, sapphire.ST_ARCH]
    cmp x5, sapphire.ARCH_AARCH64
    b.eq .ssr_a64

    // x86 instruction operands
    ldr x23, [x19, sapphire.SN_ARG1]      // X86Insn*
    ldr x24, [x23, x86_enc.XI_NOPS]
    mov x19, 0
.ssr_x86_lp:
    cmp x19, x24
    b.ge .ssr_ret
    mov x4, x86_enc.XO_SIZE
    madd x5, x19, x4, x23
    add x5, x5, x86_enc.XI_OPS          // X86Op*
    ldr x6, [x5, x86_enc.XO_KIND]
    cmp x6, x86_enc.XOP_IMM
    b.eq .ssr_x86_imm
    cmp x6, x86_enc.XOP_MEM
    b.eq .ssr_x86_mem
    cmp x6, x86_enc.XOP_FAR_PTR
    b.ne .ssr_x86_nx
    str x5, [sp, -16]!
    ldr x0, [x5, x86_enc.XO_BASE_CLS]
    mov x1, x20
    mov x2, x21
    mov x3, x22
    bl walk_expr
    ldr x5, [sp], 16
    ldr x0, [x5, x86_enc.XO_BASE_NUM]
    mov x1, x20
    mov x2, x21
    mov x3, x22
    bl walk_expr
    b .ssr_x86_nx
.ssr_x86_imm:
    ldr x0, [x5, x86_enc.XO_BASE_CLS]
    mov x1, x20
    mov x2, x21
    mov x3, x22
    bl walk_expr
    b .ssr_x86_nx
.ssr_x86_mem:
    ldr x0, [x5, x86_enc.XO_DISP]
    cbz x0, .ssr_x86_nx
    mov x1, x20
    mov x2, x21
    mov x3, x22
    bl walk_expr
.ssr_x86_nx:
    add x19, x19, 1
    b .ssr_x86_lp

.ssr_a64:
    // AArch64 instruction operands
    ldr x23, [x19, sapphire.SN_ARG1]      // A64Insn*
    ldr x24, [x23, a64_enc.AI_NOPS]
    mov x19, 0
.ssr_a64_lp:
    cmp x19, x24
    b.ge .ssr_ret
    mov x4, a64_enc.AO_SIZE
    madd x5, x19, x4, x23
    add x5, x5, a64_enc.AI_OPS          // A64Op*
    ldr x6, [x5, a64_enc.AO_KIND]
    cmp x6, a64_enc.AOP_IMM
    b.eq .ssr_a64_imm
    cmp x6, a64_enc.AOP_MOD
    b.eq .ssr_a64_mod
    cmp x6, a64_enc.AOP_MEM
    b.ne .ssr_a64_nx
    ldr x7, [x5, a64_enc.AO_A]          // mem mode
    cmp x7, a64_enc.AMEM_POST
    b.le .ssr_a64_mem_off
    cmp x7, a64_enc.AMEM_REG
    b.ne .ssr_a64_nx
    ldr x0, [x5, a64_enc.AO_G]
    cbz x0, .ssr_a64_nx
    mov x1, x20
    mov x2, x21
    mov x3, x22
    bl walk_expr
    b .ssr_a64_nx
.ssr_a64_mem_off:
    ldr x0, [x5, a64_enc.AO_E]
    cbz x0, .ssr_a64_nx
    mov x1, x20
    mov x2, x21
    mov x3, x22
    bl walk_expr
    b .ssr_a64_nx
.ssr_a64_imm:
    ldr x0, [x5, a64_enc.AO_E]
    mov x1, x20
    mov x2, x21
    mov x3, x22
    bl walk_expr
    b .ssr_a64_nx
.ssr_a64_mod:
    ldr x0, [x5, a64_enc.AO_B]
    cbz x0, .ssr_a64_nx
    mov x1, x20
    mov x2, x21
    mov x3, x22
    bl walk_expr
.ssr_a64_nx:
    add x19, x19, 1
    b .ssr_a64_lp

.ssr_data:
    ldr x23, [x19, sapphire.SN_ARG2]      // DataItem*
    ldr x24, [x19, sapphire.SN_ARG3]      // count
    mov x19, 0
.ssr_dlp:
    cmp x19, x24
    b.ge .ssr_ret
    mov x4, sapphire.DI_SIZE
    madd x5, x19, x4, x23
    ldr x6, [x5, sapphire.DI_KIND]
    cbnz x6, .ssr_dnx                   // string literal
    ldr x0, [x5, sapphire.DI_PTR]
    mov x1, x20
    mov x2, x21
    mov x3, x22
    bl walk_expr
.ssr_dnx:
    add x19, x19, 1
    b .ssr_dlp

.ssr_ret:
    ldp x23, x24, [sp, 48]
    ldp x21, x22, [sp, 32]
    ldp x19, x20, [sp, 16]
    ldp x29, x30, [sp], 64
    ret

// seed_root_asserts(x0=AssertCheck*, x1=count) — walk mod==0 assert expressions as GC roots
seed_root_asserts:
    stp x29, x30, [sp, -48]!
    stp x19, x20, [sp, 16]
    stp x21, x22, [sp, 32]
    mov x19, x0
    mov x20, x1
    mov x21, 0
.sra_lp:
    cmp x21, x20
    b.ge .sra_ret
    add x22, x19, x21, lsl 6            // AS_SIZE == 64
    ldr x1, [x22, sapphire.AS_MOD]
    cbnz x1, .sra_nx
    ldr x2, [x22, sapphire.AS_SCOPE]
    ldr x0, [x22, sapphire.AS_LHS]
    mov x3, -1
    bl walk_expr
    ldr x1, [x22, sapphire.AS_MOD]
    ldr x2, [x22, sapphire.AS_SCOPE]
    ldr x0, [x22, sapphire.AS_RHS]
    mov x3, -1
    bl walk_expr
.sra_nx:
    add x21, x21, 1
    b .sra_lp
.sra_ret:
    ldp x21, x22, [sp, 32]
    ldp x19, x20, [sp, 16]
    ldp x29, x30, [sp], 48
    ret

// scan_chunk_asserts(x0=Chunk*) — walk imported asserts in [CK_START, CK_END] for a live chunk
scan_chunk_asserts:
    stp x29, x30, [sp, -64]!
    stp x19, x20, [sp, 16]
    stp x21, x22, [sp, 32]
    stp x23, x24, [sp, 48]
    mov x19, x0                         // Chunk*
    ldr x0, [x19, CK_REG_IDX]
    cmp x0, 0
    b.lt .sca_raw
    bl core.reg_ptr
    ldr x20, [x0, sapphire.RG_ASSERTS]
    ldr x21, [x0, sapphire.RG_ASRT_LEN]
    b .sca_go
.sca_raw:
    ldr x20, [x28, sapphire.ST_ASSERTS]
    ldr x21, [x28, sapphire.ST_ASSERT_LEN]
.sca_go:
    ldr x23, [x19, CK_START]
    ldr x24, [x19, CK_END]
    mov x22, 0
.sca_lp:
    cmp x22, x21
    b.ge .sca_ret
    add x4, x20, x22, lsl 6
    ldr x5, [x4, sapphire.AS_MOD]
    ldr x6, [x19, CK_MOD]
    cmp x5, x6
    b.ne .sca_nx
    ldr x7, [x4, sapphire.AS_STMT]
    cmp x7, x23
    b.lt .sca_nx
    cmp x7, x24
    b.gt .sca_nx
    str x4, [sp, -16]!
    ldr x1, [x4, sapphire.AS_MOD]
    ldr x2, [x4, sapphire.AS_SCOPE]
    ldr x0, [x4, sapphire.AS_LHS]
    ldr x3, [x19, CK_SRC_REG]
    bl walk_expr
    ldr x4, [sp], 16
    ldr x1, [x4, sapphire.AS_MOD]
    ldr x2, [x4, sapphire.AS_SCOPE]
    ldr x0, [x4, sapphire.AS_RHS]
    ldr x3, [x19, CK_SRC_REG]
    bl walk_expr
.sca_nx:
    add x22, x22, 1
    b .sca_lp
.sca_ret:
    ldp x23, x24, [sp, 48]
    ldp x21, x22, [sp, 32]
    ldp x19, x20, [sp, 16]
    ldp x29, x30, [sp], 64
    ret

// ============================================================================
// In-Place Stream Compaction & Metadata Remapping
// ============================================================================

// compact_stream(x0=reg_idx; -1 for raw ST_STMTS, >=0 for elf64-obj RegRec)
compact_stream:
    stp x29, x30, [sp, -112]!
    stp x19, x20, [sp, 16]
    stp x21, x22, [sp, 32]
    stp x23, x24, [sp, 48]
    stp x25, x26, [sp, 64]
    // [sp, 80] = reg_ptr (or 0), [sp, 88] = old_to_new, [sp, 96] = old_len

    mov x19, x0                         // reg_idx
    cmp x19, 0
    b.lt .cs_raw
    bl core.reg_ptr
    str x0, [sp, 80]
    ldr x20, [x0, sapphire.RG_STMTS]
    ldr x21, [x0, sapphire.RG_STMT_LEN]
    b .cs_alloc
.cs_raw:
    str xzr, [sp, 80]
    ldr x20, [x28, sapphire.ST_STMTS]
    ldr x21, [x28, sapphire.ST_STMT_LEN]
.cs_alloc:
    str x21, [sp, 96]
    cbz x21, .cs_ret
    lsl x0, x21, 3                      // i64[old_len]
    bl sys.alloc
    str x0, [sp, 88]
    mov x1, 0
    mov x2, -1
.cs_init_map:
    cmp x1, x21
    b.ge .cs_walk
    str x2, [x0, x1, lsl 3]
    add x1, x1, 1
    b .cs_init_map

.cs_walk:
    mov x22, 0                          // dst = 0
    mov x23, 0                          // c = 0
    ldr x24, [x27, GC_N_CHUNKS]
.cs_clp:
    cmp x23, x24
    b.ge .cs_set_len
    ldr x4, [x27, GC_CHUNKS]
    add x25, x4, x23, lsl 6             // Chunk*
    ldr x5, [x25, CK_REG_IDX]
    cmp x5, x19
    b.ne .cs_cnx

    ldr x5, [x25, CK_FLAGS]
    ldr x26, [x25, CK_START]
    ldr x10, [x25, CK_END]
    tst x5, CKF_ALIVE
    b.eq .cs_dead_chunk

    // Live chunk: compact statements [start .. end) -> dst
.cs_live_lp:
    cmp x26, x10
    b.ge .cs_cnx
    ldr x4, [sp, 88]
    str x22, [x4, x26, lsl 3]           // old_to_new[i] = dst
    mov x5, sapphire.SN_SIZE
    madd x6, x26, x5, x20               // src Stmt*
    madd x7, x22, x5, x20               // dst Stmt*
    cmp x22, x26
    b.eq .cs_no_cpy
    // Copy SN_SIZE (120 bytes = 15 qwords)
    mov x8, 0
.cs_cpy_lp:
    ldr x9, [x6, x8]
    str x9, [x7, x8]
    add x8, x8, 8
    cmp x8, sapphire.SN_SIZE
    b.lt .cs_cpy_lp
.cs_no_cpy:
    // If STMT_ANCHOR with valid sym_idx, update sym->SM_ADDR_DEF = dst
    ldr x8, [x7, sapphire.SN_KIND]
    cmp x8, sapphire.STMT_ANCHOR
    b.ne .cs_live_nx
    ldr x0, [x7, sapphire.SN_ARG1]
    cmp x0, 0
    b.lt .cs_live_nx
    str x10, [sp, -16]!
    bl core.sym_ptr
    str x22, [x0, sapphire.SM_ADDR_DEF]
    ldr x10, [sp], 16
.cs_live_nx:
    add x22, x22, 1
    add x26, x26, 1
    b .cs_live_lp

.cs_dead_chunk:
    // Dead chunk: count removed statements & clear SM_ADDR_DEF / SM_REG_IDX on pruned labels
    sub x4, x10, x26
    ldr x5, [x28, sapphire.ST_GC_STMTS_RM]
    add x5, x5, x4
    str x5, [x28, sapphire.ST_GC_STMTS_RM]
.cs_dead_lp:
    cmp x26, x10
    b.ge .cs_cnx
    mov x5, sapphire.SN_SIZE
    madd x6, x26, x5, x20
    ldr x7, [x6, sapphire.SN_KIND]
    cbnz x7, .cs_dead_nx                // STMT_LABEL == 0
    ldr x0, [x6, sapphire.SN_ARG1]
    cmp x0, 0
    b.lt .cs_dead_nx
    str x10, [sp, -16]!
    bl core.sym_ptr
    str xzr, [x0, sapphire.SM_ADDR_DEF]
    mov x4, -1
    str x4, [x0, sapphire.SM_REG_IDX]
    ldr x10, [sp], 16
.cs_dead_nx:
    add x26, x26, 1
    b .cs_dead_lp

.cs_cnx:
    add x23, x23, 1
    b .cs_clp

.cs_set_len:
    ldr x25, [sp, 80]                   // RegRec* or 0
    cbnz x25, .cs_set_reg
    str x22, [x28, sapphire.ST_STMT_LEN]
    // Remap ST_MCASES, ST_ASSERTS, ST_MARMS
    ldr x0, [x28, sapphire.ST_MCASES]
    ldr x1, [x28, sapphire.ST_MCASE_LEN]
    ldr x2, [sp, 88]
    ldr x3, [sp, 96]
    bl remap_mcases
    str x0, [x28, sapphire.ST_MCASE_LEN]

    ldr x0, [x28, sapphire.ST_ASSERTS]
    ldr x1, [x28, sapphire.ST_ASSERT_LEN]
    ldr x2, [sp, 88]
    ldr x3, [sp, 96]
    bl remap_asserts
    str x0, [x28, sapphire.ST_ASSERT_LEN]

    ldr x0, [x28, sapphire.ST_MARMS]
    ldr x1, [x28, sapphire.ST_MARM_LEN]
    ldr x2, [sp, 88]
    ldr x3, [sp, 96]
    bl remap_marms
    str x0, [x28, sapphire.ST_MARM_LEN]
    b .cs_ret

.cs_set_reg:
    str x22, [x25, sapphire.RG_STMT_LEN]
    ldr x0, [x25, sapphire.RG_MCASES]
    ldr x1, [x25, sapphire.RG_MCASE_LEN]
    ldr x2, [sp, 88]
    ldr x3, [sp, 96]
    bl remap_mcases
    str x0, [x25, sapphire.RG_MCASE_LEN]

    ldr x0, [x25, sapphire.RG_ASSERTS]
    ldr x1, [x25, sapphire.RG_ASRT_LEN]
    ldr x2, [sp, 88]
    ldr x3, [sp, 96]
    bl remap_asserts
    str x0, [x25, sapphire.RG_ASRT_LEN]

    ldr x0, [x25, sapphire.RG_MARMS]
    ldr x1, [x25, sapphire.RG_MARM_LEN]
    ldr x2, [sp, 88]
    ldr x3, [sp, 96]
    bl remap_marms
    str x0, [x25, sapphire.RG_MARM_LEN]

.cs_ret:
    ldp x25, x26, [sp, 64]
    ldp x23, x24, [sp, 48]
    ldp x21, x22, [sp, 32]
    ldp x19, x20, [sp, 16]
    ldp x29, x30, [sp], 112
    ret

// remap_mcases(x0=arr, x1=len, x2=old_to_new, x3=old_len) -> x0=new_len
remap_mcases:
    mov x4, 0                           // i
    mov x5, 0                           // dst
.rmc_lp:
    cmp x4, x1
    b.ge .rmc_done
    add x6, x0, x4, lsl 6               // MC_SIZE == 64
    ldr x7, [x6, sapphire.MC_STMT_IDX]
    cmp x7, x3
    b.ge .rmc_keep_end
    ldr x8, [x2, x7, lsl 3]
    cmp x8, 0
    b.lt .rmc_nx                        // dropped!
    str x8, [x6, sapphire.MC_STMT_IDX]
.rmc_keep_end:
    cmp x5, x4
    b.eq .rmc_inc
    add x9, x0, x5, lsl 6
    ldp x10, x11, [x6, 0]
    stp x10, x11, [x9, 0]
    ldp x10, x11, [x6, 16]
    stp x10, x11, [x9, 16]
    ldp x10, x11, [x6, 32]
    stp x10, x11, [x9, 32]
    ldp x10, x11, [x6, 48]
    stp x10, x11, [x9, 48]
.rmc_inc:
    add x5, x5, 1
.rmc_nx:
    add x4, x4, 1
    b .rmc_lp
.rmc_done:
    mov x0, x5
    ret

// remap_asserts(x0=arr, x1=len, x2=old_to_new, x3=old_len) -> x0=new_len
remap_asserts:
    mov x4, 0                           // i
    mov x5, 0                           // dst
.ras_lp:
    cmp x4, x1
    b.ge .ras_done
    add x6, x0, x4, lsl 6               // AS_SIZE == 64
    ldr x7, [x6, sapphire.AS_STMT]
    cmp x7, x3
    b.ge .ras_keep_copy
    ldr x8, [x2, x7, lsl 3]
    cmp x8, 0
    b.ge .ras_set
    // Statement was pruned: keep top-level (mod==0) asserts, drop pruned imported ones
    ldr x9, [x6, sapphire.AS_MOD]
    cbnz x9, .ras_nx
    mov x8, 0
.ras_set:
    str x8, [x6, sapphire.AS_STMT]
.ras_keep_copy:
    cmp x5, x4
    b.eq .ras_inc
    add x9, x0, x5, lsl 6
    ldp x10, x11, [x6, 0]
    stp x10, x11, [x9, 0]
    ldp x10, x11, [x6, 16]
    stp x10, x11, [x9, 16]
    ldp x10, x11, [x6, 32]
    stp x10, x11, [x9, 32]
    ldp x10, x11, [x6, 48]
    stp x10, x11, [x9, 48]
.ras_inc:
    add x5, x5, 1
.ras_nx:
    add x4, x4, 1
    b .ras_lp
.ras_done:
    mov x0, x5
    ret

// remap_marms(x0=arr, x1=len, x2=old_to_new, x3=old_len) -> x0=new_len
remap_marms:
    mov x4, 0                           // i
    mov x5, 0                           // dst
.rma_lp:
    cmp x4, x1
    b.ge .rma_done
    add x6, x0, x4, lsl 6               // MAM_SIZE == 64
    ldr x7, [x6, sapphire.MAM_CMP_START]
    cmp x7, x3
    b.ge .rma_nx
    ldr x8, [x2, x7, lsl 3]
    cmp x8, 0
    b.lt .rma_nx                        // arm pruned
    str x8, [x6, sapphire.MAM_CMP_START]
    ldr x7, [x6, sapphire.MAM_BODY_START]
    cmp x7, x3
    b.ge .rma_nx
    ldr x8, [x2, x7, lsl 3]
    cmp x8, 0
    b.lt .rma_nx
    str x8, [x6, sapphire.MAM_BODY_START]
    ldr x7, [x6, sapphire.MAM_BODY_END]
    cmp x7, 0
    b.le .rma_nx
    sub x7, x7, 1
    cmp x7, x3
    b.ge .rma_nx
    ldr x8, [x2, x7, lsl 3]
    cmp x8, 0
    b.lt .rma_nx
    add x8, x8, 1
    str x8, [x6, sapphire.MAM_BODY_END]
    ldr x9, [x6, sapphire.MAM_HAS_EXIT]
    cbz x9, .rma_copy
    ldr x7, [x6, sapphire.MAM_EXIT_IDX]
    cmp x7, x3
    b.ge .rma_no_exit
    ldr x8, [x2, x7, lsl 3]
    cmp x8, 0
    b.lt .rma_no_exit
    str x8, [x6, sapphire.MAM_EXIT_IDX]
    b .rma_copy
.rma_no_exit:
    str xzr, [x6, sapphire.MAM_HAS_EXIT]
.rma_copy:
    cmp x5, x4
    b.eq .rma_inc
    add x9, x0, x5, lsl 6
    ldp x10, x11, [x6, 0]
    stp x10, x11, [x9, 0]
    ldp x10, x11, [x6, 16]
    stp x10, x11, [x9, 16]
    ldp x10, x11, [x6, 32]
    stp x10, x11, [x9, 32]
    ldp x10, x11, [x6, 48]
    stp x10, x11, [x9, 48]
.rma_inc:
    add x5, x5, 1
.rma_nx:
    add x4, x4, 1
    b .rma_lp
.rma_done:
    mov x0, x5
    ret
